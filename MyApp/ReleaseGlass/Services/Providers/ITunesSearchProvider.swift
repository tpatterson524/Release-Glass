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

/// Apple iTunes Search API provider: zero authentication, zero API keys, high-res 1000x1000 artwork,
/// and exact release dates for catalog and pre-order releases.
///
/// Apple enforces an undocumented ~20 calls/minute rate limit per IP; `sharedThrottle` paces requests
/// across all callers at 3.1-second intervals (~19 calls/min) and backs off cleanly on 403/429.
struct ITunesSearchProvider: ReleaseProvider {
    nonisolated static let sharedThrottle = RequestThrottle(interval: .milliseconds(3100))
    /// Retries after a 403 or 429 before giving up with `ProviderError.rateLimited`.
    static let maxRetries = 3

    let id = ProviderID.itunes

    private let country: String
    private let session: URLSession
    private let throttle: RequestThrottle
    private let base = "https://itunes.apple.com"

    nonisolated init(
        country: String = Locale.current.region?.identifier ?? "US",
        session: URLSession = .shared,
        throttle: RequestThrottle = ITunesSearchProvider.sharedThrottle
    ) {
        self.country = country
        self.session = session
        self.throttle = throttle
    }

    // MARK: ReleaseProvider

    func searchArtists(matching query: String) async throws -> [ProviderArtist] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        guard let url = URL.providerURL(
            "\(base)/search",
            query: [
                ("term", trimmed),
                ("media", "music"),
                ("entity", "musicArtist"),
                ("limit", "15"),
                ("country", country)
            ]
        ) else { throw ProviderError.badURL }

        let response: ITunesResponse = try await get(url)
        return response.results.compactMap { item -> ProviderArtist? in
            guard item.wrapperType == "artist",
                  let artistID = item.artistId,
                  let name = item.artistName
            else { return nil }

            return ProviderArtist(
                source: .itunes,
                sourceID: String(artistID),
                name: name,
                sortName: nil,
                imageURL: nil, // iTunes artist objects do not include artist headshots
                detail: item.primaryGenreName
            )
        }
    }

    func releases(forArtistWithID sourceID: String) async throws -> [ProviderRelease] {
        guard let url = URL.providerURL(
            "\(base)/lookup",
            query: [
                ("id", sourceID),
                ("media", "music"),
                ("entity", "album"),
                ("limit", "200"),
                ("sort", "recent"),
                ("country", country)
            ]
        ) else { throw ProviderError.badURL }

        let response: ITunesResponse = try await get(url)
        return response.results.compactMap { item -> ProviderRelease? in
            // The first result in /lookup is usually the artist wrapper itself; skip non-collections.
            guard item.wrapperType == "collection",
                  let collectionID = item.collectionId,
                  let title = item.collectionName
            else { return nil }

            let parsed = PartialDate.parse(item.releaseDate)
            return ProviderRelease(
                source: .itunes,
                sourceID: String(collectionID),
                title: Self.cleanTitle(title),
                type: Self.inferType(
                    rawTitle: title,
                    collectionType: item.collectionType,
                    trackCount: item.trackCount
                ),
                isShortForm: Self.isShortForm(rawTitle: title, trackCount: item.trackCount),
                releaseDate: parsed?.date,
                datePrecision: parsed?.precision ?? .unknown,
                artworkURL: Self.highResArtworkURL(from: item.artworkUrl100),
                trackCount: item.trackCount,
                storeURL: item.collectionViewUrl.flatMap(URL.init(string:))
            )
        }
    }

    // MARK: Request plumbing

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        var attempt = 0

        while true {
            attempt += 1
            try await throttle.wait()

            var request = URLRequest(url: url)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.timeoutInterval = 20

            let (data, http) = try await HTTP.data(for: request, session: session)

            switch http.statusCode {
            case 200..<300:
                do {
                    return try JSONDecoder().decode(T.self, from: data)
                } catch {
                    throw ProviderError.decoding(String(describing: error))
                }
            case 403, 429:
                // Apple sometimes returns 403 or 429 when the ~20 req/min window is exceeded.
                // Both get the same limited number of retries. (A `where` clause here would
                // only apply to the last pattern, which once let a persistent 403 retry forever.)
                let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
                guard attempt <= Self.maxRetries else {
                    throw ProviderError.rateLimited(retryAfter: retryAfter)
                }
                let wait = retryAfter ?? Double(10 * attempt)
                try await Task.sleep(for: .seconds(min(max(wait, 2), 60)))
            default:
                throw ProviderError.http(status: http.statusCode, message: nil)
            }
        }
    }

    // MARK: Mapping helpers

    /// Upgrades Apple's `100x100bb` thumbnail URL to `1000x1000bb` for crisp Liquid Glass backdrops.
    static func highResArtworkURL(from urlString: String?) -> URL? {
        guard let urlString, !urlString.isEmpty else { return nil }
        let upgraded = urlString.replacingOccurrences(of: "100x100bb", with: "1000x1000bb")
        return URL(string: upgraded)
    }

    /// Strips Apple's trailing " - Single" or " - EP" convention while keeping the original title clean.
    private static func cleanTitle(_ raw: String) -> String {
        for suffix in [" - Single", " - EP"] where raw.hasSuffix(suffix) {
            return String(raw.dropLast(suffix.count))
        }
        return raw
    }

    /// Apple's Search API returns `collectionType == "Album"` for almost everything and encodes
    /// singles/EPs in the `collectionName` suffix ("Title - Single", "Title - EP").
    private static func inferType(rawTitle: String, collectionType: String?, trackCount: Int?) -> ReleaseType {
        let lower = rawTitle.lowercased()
        if lower.hasSuffix(" - single") {
            return .single
        }
        if isEPTitle(lower) {
            return .ep
        }
        if lower.contains("(live)") || lower.contains("[live]") || lower.hasSuffix(" - live") {
            return .live
        }
        if lower.contains("soundtrack") || lower.contains("original motion picture") {
            return .soundtrack
        }
        if collectionType?.lowercased() == "compilation" {
            return .compilation
        }
        if let count = trackCount, count <= 3 {
            return .single
        }
        return .album
    }

    /// Single or EP versus full-length, whatever else the title says ("Live", "Soundtrack"): Apple
    /// suffixes singles and EPs, and anything of three tracks or fewer counts as a single.
    private static func isShortForm(rawTitle: String, trackCount: Int?) -> Bool {
        let lower = rawTitle.lowercased()
        if lower.hasSuffix(" - single") || isEPTitle(lower) { return true }
        if let count = trackCount, count <= 3 { return true }
        return false
    }

    private static func isEPTitle(_ lower: String) -> Bool {
        lower.hasSuffix(" - ep") || lower.hasSuffix(" ep") || lower.contains("(ep)") || lower.contains("[ep]")
    }
}

// MARK: - Wire types

private struct ITunesResponse: Decodable {
    let resultCount: Int
    let results: [ITunesItem]
}

private struct ITunesItem: Decodable {
    let wrapperType: String?
    let artistId: Int?
    let artistName: String?
    let primaryGenreName: String?

    let collectionId: Int?
    let collectionName: String?
    let collectionType: String?
    let collectionViewUrl: String?
    let artworkUrl100: String?
    let releaseDate: String?
    let trackCount: Int?
}
