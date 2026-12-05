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

/// Spaces requests at least `interval` apart, across every caller. MusicBrainz allows
/// roughly one request per second per IP and blocks clients that exceed it.
actor RequestThrottle {
    private let interval: Duration
    private var nextSlot = ContinuousClock.now

    init(interval: Duration) {
        self.interval = interval
    }

    func wait() async throws {
        let now = ContinuousClock.now
        let slot = max(nextSlot, now)
        nextSlot = slot.advanced(by: interval)
        if slot > now {
            try await Task.sleep(until: slot, clock: .continuous)
        }
    }
}

/// MusicBrainz provider: canonical artist identity, release-group types and announced dates.
/// Free for non-commercial use, which covers a personal app. Requires a User-Agent with contact info.
struct MusicBrainzProvider: ReleaseProvider {
    /// Shared so that every provider instance in the app respects one global 1 request/second budget.
    static let sharedThrottle = RequestThrottle(interval: .milliseconds(1100))

    let id = ProviderID.musicBrainz

    private let contact: String
    private let appVersion: String
    private let session: URLSession
    private let throttle: RequestThrottle
    private let base = "https://musicbrainz.org/ws/2"

    init(
        contact: String,
        appVersion: String = "0.1",
        session: URLSession = .shared,
        throttle: RequestThrottle = MusicBrainzProvider.sharedThrottle
    ) {
        self.contact = contact.trimmingCharacters(in: .whitespacesAndNewlines)
        self.appVersion = appVersion
        self.session = session
        self.throttle = throttle
    }

    // MARK: ReleaseProvider

    func searchArtists(matching query: String) async throws -> [ProviderArtist] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        guard let url = URL.providerURL(
            "\(base)/artist",
            query: [("query", trimmed), ("limit", "10"), ("fmt", "json")]
        ) else { throw ProviderError.badURL }

        let response: ArtistSearchResponse = try await get(url)
        return response.artists.map(Self.makeArtist)
    }

    func releases(forArtistWithID sourceID: String) async throws -> [ProviderRelease] {
        var offset = 0
        var results: [ProviderRelease] = []

        for _ in 0..<10 { // hard cap: 1,000 release groups
            guard let url = URL.providerURL(
                "\(base)/release-group",
                query: [("artist", sourceID), ("limit", "100"), ("offset", String(offset)), ("fmt", "json")]
            ) else { throw ProviderError.badURL }

            let page: ReleaseGroupPage = try await get(url)
            results += page.releaseGroups.map(Self.makeRelease)
            offset += page.releaseGroups.count
            if page.releaseGroups.isEmpty || offset >= page.releaseGroupCount { break }
        }
        return results
    }

    // MARK: Identity resolution

    /// Finds the MusicBrainz artist whose name matches `name` (ignoring case, accents and punctuation).
    /// Returns nil unless the match is confident, so a wrong artist never gets linked silently.
    func resolveArtist(named name: String) async throws -> ProviderArtist? {
        let escaped = name
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        guard let url = URL.providerURL(
            "\(base)/artist",
            query: [("query", "artist:\"\(escaped)\""), ("limit", "5"), ("fmt", "json")]
        ) else { throw ProviderError.badURL }

        let response: ArtistSearchResponse = try await get(url)
        let target = Release.normalisedKey(name)
        return response.artists
            .first { ($0.score ?? 0) >= 90 && Release.normalisedKey($0.name) == target }
            .map(Self.makeArtist)
    }

    // MARK: Request plumbing

    private func userAgent() throws -> String {
        guard !contact.isEmpty else { throw ProviderError.missingContact }
        return "ReleaseGlass/\(appVersion) ( \(contact) )"
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        let agent = try userAgent()
        var attempt = 0

        while true {
            attempt += 1
            try await throttle.wait()

            var request = URLRequest(url: url)
            request.setValue(agent, forHTTPHeaderField: "User-Agent")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.timeoutInterval = 25

            let (data, http) = try await HTTP.data(for: request, session: session)

            switch http.statusCode {
            case 200..<300:
                do {
                    return try JSONDecoder().decode(T.self, from: data)
                } catch {
                    throw ProviderError.decoding(String(describing: error))
                }
            case 503 where attempt < 3: // MusicBrainz answers 503 when it is throttling you.
                try await Task.sleep(for: .seconds(2 * attempt))
            case 503:
                throw ProviderError.rateLimited(retryAfter: nil)
            default:
                throw ProviderError.http(status: http.statusCode, message: nil)
            }
        }
    }

    // MARK: Mapping

    private static func makeArtist(_ artist: MBArtist) -> ProviderArtist {
        ProviderArtist(
            source: .musicBrainz,
            sourceID: artist.id,
            name: artist.name,
            sortName: artist.sortName,
            imageURL: nil,
            detail: artist.disambiguation?.isEmpty == false ? artist.disambiguation : nil
        )
    }

    private static func makeRelease(_ group: MBReleaseGroup) -> ProviderRelease {
        let parsed = PartialDate.parse(group.firstReleaseDate)
        return ProviderRelease(
            source: .musicBrainz,
            sourceID: group.id,
            title: group.title,
            type: ReleaseType(musicBrainzPrimary: group.primaryType, secondary: group.secondaryTypes ?? []),
            isShortForm: ReleaseType.isShortForm(musicBrainzPrimary: group.primaryType),
            releaseDate: parsed?.date,
            datePrecision: parsed?.precision ?? .unknown,
            // Cover Art Archive redirects to the front cover. It 404s when no art exists,
            // so the UI should fall back gracefully (Spotify art usually wins anyway).
            artworkURL: URL(string: "https://coverartarchive.org/release-group/\(group.id)/front-500"),
            trackCount: nil,
            storeURL: URL(string: "https://musicbrainz.org/release-group/\(group.id)")
        )
    }
}

// MARK: - Wire types (MusicBrainz uses hyphenated keys, so CodingKeys are explicit)

private struct ArtistSearchResponse: Decodable {
    let artists: [MBArtist]
}

private struct MBArtist: Decodable {
    let id: String
    let name: String
    let sortName: String?
    let disambiguation: String?
    let score: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, disambiguation, score
        case sortName = "sort-name"
    }
}

private struct ReleaseGroupPage: Decodable {
    let releaseGroupCount: Int
    let releaseGroups: [MBReleaseGroup]

    enum CodingKeys: String, CodingKey {
        case releaseGroupCount = "release-group-count"
        case releaseGroups = "release-groups"
    }
}

private struct MBReleaseGroup: Decodable {
    let id: String
    let title: String
    let primaryType: String?
    let secondaryTypes: [String]?
    let firstReleaseDate: String?

    enum CodingKeys: String, CodingKey {
        case id, title
        case primaryType = "primary-type"
        case secondaryTypes = "secondary-types"
        case firstReleaseDate = "first-release-date"
    }
}
