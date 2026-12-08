//
// Release Glass: a native macOS music discography and upcoming-release tracker.
// Copyright (C) 2026 tpatterson524
//
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 3 of the License.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program. If not, see <https://www.gnu.org/licenses/>.
//

import Foundation
import SwiftData

/// Resolves canonical `open.spotify.com/album/...` URLs from MusicBrainz URL relationships (zero-auth).
actor SpotifyLinkService {
    private let session: URLSession
    private var attemptedReleaseIDs: Set<UUID> = []

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Resolves a direct Spotify album URL using a MusicBrainz release-group MBID and/or artist + release title.
    func resolveSpotifyURL(
        releaseGroupID: String?,
        artistName: String?,
        releaseTitle: String
    ) async -> URL? {
        // 1. Direct lookup on the canonical release-group + its child releases' URL relations
        if let releaseGroupID, !releaseGroupID.isEmpty,
           let url = await lookupByReleaseGroup(mbid: releaseGroupID) {
            return url
        }

        guard let artistName, !artistName.isEmpty, !releaseTitle.isEmpty else {
            return nil
        }

        // 2. Search MusicBrainz release-groups using cleaned title (strips "(Deluxe)", "- Single", etc.)
        let candidateTitles = Self.titleVariants(for: releaseTitle)
        for titleVariant in candidateTitles {
            if let searchedMBID = await searchReleaseGroupMBID(artistName: artistName, title: titleVariant) {
                try? await Task.sleep(for: .milliseconds(1100))
                if let url = await lookupByReleaseGroup(mbid: searchedMBID) {
                    return url
                }
            }
            try? await Task.sleep(for: .milliseconds(1100))
        }

        // 3. Direct release search fallback (catches edition-specific releases like "(Deluxe)")
        for titleVariant in candidateTitles {
            if let url = await searchReleaseDirectly(artistName: artistName, title: titleVariant) {
                return url
            }
            try? await Task.sleep(for: .milliseconds(1100))
        }

        return nil
    }

    /// Batch-resolves missing `spotifyURL` values in the background.
    @MainActor
    func refreshMissingLinks(in container: ModelContainer, limit: Int = 25) async {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<Release>(
            predicate: #Predicate<Release> { release in
                release.spotifyURL == nil && !release.isHidden
            },
            sortBy: [SortDescriptor(\.releaseDate, order: .reverse)]
        )

        guard let candidates = try? context.fetch(descriptor), !candidates.isEmpty else { return }

        var processed = 0
        for release in candidates {
            guard processed < limit else { break }
            let alreadyTried = await markAttempted(release.id)
            guard !alreadyTried else { continue }

            processed += 1
            if let resolved = await resolveSpotifyURL(
                releaseGroupID: release.musicBrainzReleaseGroupID,
                artistName: release.artist?.name,
                releaseTitle: release.title
            ) {
                release.spotifyURL = resolved
                try? context.save()
            }

            // Respect MusicBrainz's 1 request/second rate limit.
            try? await Task.sleep(for: .milliseconds(1100))
        }
    }

    // MARK: Private MusicBrainz Queries

    private func lookupByReleaseGroup(mbid: String) async -> URL? {
        var rgComponents = URLComponents(string: "https://musicbrainz.org/ws/2/release-group/\(mbid)")
        rgComponents?.queryItems = [
            URLQueryItem(name: "inc", value: "url-rels"),
            URLQueryItem(name: "fmt", value: "json")
        ]
        if let rgURL = rgComponents?.url,
           let data = await fetchJSON(from: rgURL),
           let decoded = try? JSONDecoder().decode(MBEntityRelsResponse.self, from: data),
           let spotify = extractSpotifyAlbumURL(from: decoded.relations) {
            return spotify
        }

        try? await Task.sleep(for: .milliseconds(1100))
        var relComponents = URLComponents(string: "https://musicbrainz.org/ws/2/release")
        relComponents?.queryItems = [
            URLQueryItem(name: "release-group", value: mbid),
            URLQueryItem(name: "inc", value: "url-rels"),
            URLQueryItem(name: "limit", value: "50"),
            URLQueryItem(name: "fmt", value: "json")
        ]
        guard let relURL = relComponents?.url,
              let data = await fetchJSON(from: relURL),
              let decoded = try? JSONDecoder().decode(MBReleaseBrowseResponse.self, from: data) else {
            return nil
        }

        for release in decoded.releases ?? [] {
            if let spotify = extractSpotifyAlbumURL(from: release.relations) {
                return spotify
            }
        }
        return nil
    }

    private func searchReleaseGroupMBID(artistName: String, title: String) async -> String? {
        let escapedArtist = Self.escapeLucene(artistName)
        let escapedTitle = Self.escapeLucene(title)
        let query = "artist:\"\(escapedArtist)\" AND releasegroup:\"\(escapedTitle)\""

        var components = URLComponents(string: "https://musicbrainz.org/ws/2/release-group")
        components?.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "limit", value: "5"),
            URLQueryItem(name: "fmt", value: "json")
        ]
        guard let url = components?.url,
              let data = await fetchJSON(from: url),
              let decoded = try? JSONDecoder().decode(MBReleaseGroupSearchResponse.self, from: data),
              let top = decoded.releaseGroups?.first,
              (top.score ?? 0) >= 80 else {
            return nil
        }
        return top.id
    }

    private func searchReleaseDirectly(artistName: String, title: String) async -> URL? {
        let escapedArtist = Self.escapeLucene(artistName)
        let escapedTitle = Self.escapeLucene(title)
        let query = "artist:\"\(escapedArtist)\" AND release:\"\(escapedTitle)\""

        var components = URLComponents(string: "https://musicbrainz.org/ws/2/release")
        components?.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "inc", value: "url-rels"),
            URLQueryItem(name: "limit", value: "15"),
            URLQueryItem(name: "fmt", value: "json")
        ]
        guard let url = components?.url,
              let data = await fetchJSON(from: url),
              let decoded = try? JSONDecoder().decode(MBReleaseBrowseResponse.self, from: data) else {
            return nil
        }

        for release in decoded.releases ?? [] {
            if let spotify = extractSpotifyAlbumURL(from: release.relations) {
                return spotify
            }
        }
        return nil
    }

    private func fetchJSON(from url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        let contact = UserDefaults.standard.string(forKey: "musicBrainzContact")?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let uaContact = (contact?.isEmpty == false) ? contact! : "https://github.com/tpatterson524/Release-Glass"
        request.setValue("ReleaseGlass/1.0 ( \(uaContact) )", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return nil
        }
        return data
    }

    private func extractSpotifyAlbumURL(from relations: [MBRelation]?) -> URL? {
        guard let relations else { return nil }
        for rel in relations {
            guard let resource = rel.url?.resource,
                  let url = URL(string: resource),
                  let host = url.host?.lowercased(),
                  host == "open.spotify.com" else {
                continue
            }
            // Match both /album/<id> and /intl-xx/album/<id>
            let parts = url.pathComponents.filter { $0 != "/" }
            if let albumIndex = parts.firstIndex(of: "album"),
               parts.indices.contains(albumIndex + 1) {
                let albumID = parts[albumIndex + 1]
                return URL(string: "https://open.spotify.com/album/\(albumID)")
            }
        }
        return nil
    }

    /// Generates the raw title plus a stripped base title without "(Deluxe)", "[Explicit]", or " - Single" suffixes.
    private static func titleVariants(for rawTitle: String) -> [String] {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleaned = trimmed

        // Strip trailing " - Single" or " - EP"
        for suffix in [" - Single", " - EP", " - single", " - ep"] where cleaned.hasSuffix(suffix) {
            cleaned.removeLast(suffix.count)
        }

        // Strip trailing parenthetical or bracketed edition tags like "(Deluxe)" or "[Explicit]"
        cleaned = cleaned.replacingOccurrences(
            of: #"\s*[\(\[][^\)\]]*(deluxe|edition|explicit|clean|remaster|bonus|version|pt\.|part)[^\)\]]*[\)\]]\s*$"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        ).trimmingCharacters(in: .whitespacesAndNewlines)

        if cleaned.isEmpty || cleaned.caseInsensitiveCompare(trimmed) == .orderedSame {
            return [trimmed]
        }
        return [trimmed, cleaned]
    }

    private static func escapeLucene(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private func markAttempted(_ id: UUID) -> Bool {
        if attemptedReleaseIDs.contains(id) { return true }
        attemptedReleaseIDs.insert(id)
        return false
    }
}

// MARK: - MusicBrainz Decodables

private nonisolated struct MBEntityRelsResponse: Decodable, Sendable {
    let relations: [MBRelation]?
}

private nonisolated struct MBReleaseBrowseResponse: Decodable, Sendable {
    let releases: [MBEntityRelsResponse]?
}

private nonisolated struct MBReleaseGroupSearchResponse: Decodable, Sendable {
    let releaseGroups: [MBReleaseGroupHit]?

    enum CodingKeys: String, CodingKey {
        case releaseGroups = "release-groups"
    }
}

private nonisolated struct MBReleaseGroupHit: Decodable, Sendable {
    let id: String
    let score: Int?
}

private nonisolated struct MBRelation: Decodable, Sendable {
    struct TargetURL: Decodable, Sendable {
        let resource: String?
    }
    let url: TargetURL?
}