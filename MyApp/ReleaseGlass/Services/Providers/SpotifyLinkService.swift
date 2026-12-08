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

/// Resolves exact Spotify album URLs from iTunes release links using the zero-auth Odesli (`api.song.link`) endpoint.
actor SpotifyLinkService {
    private let session: URLSession
    private var attemptedReleaseIDs: Set<UUID> = []

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Queries Odesli for a single iTunes album URL and returns the canonical `open.spotify.com` URL if available.
    func resolveSpotifyURL(fromITunesURL itunesURL: URL) async -> URL? {
        var components = URLComponents(string: "https://api.song.link/v1-alpha.1/links")
        components?.queryItems = [
            URLQueryItem(name: "url", value: itunesURL.absoluteString),
            URLQueryItem(name: "userCountry", value: "US")
        ]
        guard let requestURL = components?.url else { return nil }

        var request = URLRequest(url: requestURL)
        request.timeoutInterval = 12
        request.setValue("ReleaseGlass/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(OdesliResponse.self, from: data),
              let rawSpotifyURL = decoded.linksByPlatform["spotify"]?.url else {
            return nil
        }

        return URL(string: rawSpotifyURL)
    }

    /// Batch-resolves missing `spotifyURL` values for releases that have an `itunesID`.
    @MainActor
    func refreshMissingLinks(in container: ModelContainer, limit: Int = 25) async {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<Release>(
            predicate: #Predicate<Release> { release in
                release.spotifyURL == nil && release.itunesID != nil && !release.isHidden
            },
            sortBy: [SortDescriptor(\.releaseDate, order: .reverse)]
        )

        guard let candidates = try? context.fetch(descriptor), !candidates.isEmpty else { return }

        var processed = 0
        for release in candidates {
            guard processed < limit else { break }
            let alreadyTried = await markAttempted(release.id)
            guard !alreadyTried else { continue }

            guard let lookupURL = release.itunesLookupURL else { continue }
            processed += 1

            if let resolved = await resolveSpotifyURL(fromITunesURL: lookupURL) {
                release.spotifyURL = resolved
                try? context.save()
            }

            // Stay well below Odesli's unauthenticated rate limit (~10 req/min).
            try? await Task.sleep(for: .milliseconds(750))
        }
    }

    private func markAttempted(_ id: UUID) -> Bool {
        if attemptedReleaseIDs.contains(id) { return true }
        attemptedReleaseIDs.insert(id)
        return false
    }
}

private struct OdesliResponse: Decodable {
    struct PlatformLink: Decodable {
        let url: String?
    }
    let linksByPlatform: [String: PlatformLink]
}

extension Release {
    /// Canonical Apple Music / iTunes album URL suitable for cross-platform lookup.
    var itunesLookupURL: URL? {
        if let storeURL,
           let host = storeURL.host?.lowercased(),
           host.contains("apple.com") || host.contains("itunes.com") {
            return storeURL
        }
        if let itunesID, !itunesID.isEmpty {
            return URL(string: "https://music.apple.com/us/album/\(itunesID)")
        }
        return nil
    }
}