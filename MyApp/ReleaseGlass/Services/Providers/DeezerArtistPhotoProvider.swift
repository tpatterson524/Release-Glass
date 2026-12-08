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

/// A verified artist photo. Only the URL is ever stored; Deezer's developer FAQ says images
/// themselves may not be stored, so the UI loads them straight from Deezer's CDN.
struct ArtistPhoto: Sendable, Equatable {
    enum Source: String, Sendable { case deezer }

    /// The 1000x1000 image. Use `URL.deezerSized(_:)` for smaller renditions.
    let url: URL
    let source: Source
    let sourceArtistID: String
}

/// Finds an artist's photo on Deezer's public API (no key). Deezer's search is fuzzy
/// ("daft punk" also returns Justice), so a photo is accepted only when the artist's name matches
/// AND at least one of its albums shares a title with a release we already know about.
struct DeezerArtistPhotoProvider: Sendable {
    /// Deezer allows 50 requests per 5 seconds. 4 per second stays far under that.
    nonisolated static let sharedThrottle = RequestThrottle(interval: .milliseconds(250))

    private let session: URLSession
    private let throttle: RequestThrottle
    private let base = "https://api.deezer.com"

    nonisolated init(
        session: URLSession = .shared,
        throttle: RequestThrottle = DeezerArtistPhotoProvider.sharedThrottle
    ) {
        self.session = session
        self.throttle = throttle
    }

    /// - Parameter knownReleaseTitles: Titles of this artist's releases from iTunes / MusicBrainz.
    ///   With none, the match can't be verified, so this returns nil.
    func photo(forArtistNamed name: String, knownReleaseTitles: [String]) async throws -> ArtistPhoto? {
        let known = Set(knownReleaseTitles.map(Release.normalisedKey).filter { !$0.isEmpty })
        guard !known.isEmpty else { return nil }

        guard let searchURL = URL.providerURL(
            "\(base)/search/artist",
            query: [("q", name), ("limit", "10")]
        ) else { throw ProviderError.badURL }
        let search: ListResponse<DeezerArtist> = try await get(searchURL)

        for candidate in Self.rankedCandidates(search.data, for: name).prefix(3) {
            // Artists without a photo get a URL with an empty hash segment. Skip them before spending a request.
            guard let photoURL = candidate.bestPhotoURL else { continue }

            let titles = try await albumTitles(forArtistID: candidate.id)
            if titles.contains(where: { known.contains(Release.normalisedKey($0)) }) {
                return ArtistPhoto(url: photoURL, source: .deezer, sourceArtistID: String(candidate.id))
            }
        }
        return nil
    }

    /// A best-effort photo for a search-result row, before the artist is followed (so there are no known
    /// release titles to verify against). Deliberately conservative: returns a photo only when exactly one
    /// Deezer artist has this exact name (ignoring case, not accents). The photo saved when you follow
    /// still comes from the verified `photo(forArtistNamed:knownReleaseTitles:)` path.
    func previewPhotoURL(forArtistNamed name: String) async throws -> URL? {
        guard let url = URL.providerURL(
            "\(base)/search/artist",
            query: [("q", name), ("limit", "10")]
        ) else { throw ProviderError.badURL }
        let search: ListResponse<DeezerArtist> = try await get(url)

        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sameName = search.data.filter {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == wanted
        }
        guard sameName.count == 1 else { return nil }
        return sameName[0].bestPhotoURL
    }

    // MARK: Matching

    /// Name matches only. An exact (accent-sensitive) match ranks first, so "Chloe" beats "Chlöe",
    /// then more fans. Accent-insensitive matches stay in the list because album verification decides.
    private static func rankedCandidates(_ artists: [DeezerArtist], for name: String) -> [DeezerArtist] {
        let loose = Release.normalisedKey(name)
        let strict = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        func isStrictMatch(_ artist: DeezerArtist) -> Bool {
            artist.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == strict
        }

        return artists
            .filter { Release.normalisedKey($0.name) == loose }
            .sorted { lhs, rhs in
                let (l, r) = (isStrictMatch(lhs), isStrictMatch(rhs))
                if l != r { return l }
                return (lhs.nbFan ?? 0) > (rhs.nbFan ?? 0)
            }
    }

    /// A real photo URL has a hex hash after `/images/artist/`; the no-photo placeholder has none.
    static func isRealPhoto(_ urlString: String) -> Bool {
        urlString.range(of: #"/images/artist/[0-9a-fA-F]+/"#, options: .regularExpression) != nil
    }

    private func albumTitles(forArtistID id: Int) async throws -> [String] {
        guard let url = URL.providerURL("\(base)/artist/\(id)/albums", query: [("limit", "100")]) else {
            throw ProviderError.badURL
        }
        let albums: ListResponse<DeezerAlbum> = try await get(url)
        return albums.data.map(\.title)
    }

    // MARK: Request plumbing

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        var attempt = 0

        while true {
            attempt += 1
            try await throttle.wait()

            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            let (data, http) = try await HTTP.data(for: request, session: session)

            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase

            guard (200..<300).contains(http.statusCode) else {
                if http.statusCode == 429, attempt < 3 {
                    try await Task.sleep(for: .seconds(5 * attempt))
                    continue
                }
                throw ProviderError.http(status: http.statusCode, message: nil)
            }

            if let value = try? decoder.decode(T.self, from: data) { return value }

            // Deezer reports some failures as HTTP 200 with an error body (4 = quota, 700 = busy).
            if let envelope = try? decoder.decode(ErrorEnvelope.self, from: data) {
                if [4, 700].contains(envelope.error.code ?? 0), attempt < 3 {
                    try await Task.sleep(for: .seconds(5 * attempt))
                    continue
                }
                throw ProviderError.http(status: envelope.error.code ?? http.statusCode, message: envelope.error.message)
            }
            throw ProviderError.decoding("Unrecognised Deezer response")
        }
    }
}

extension URL {
    /// Deezer's CDN serves one image at several sizes by changing the size in the path.
    /// Only sizes seen in Deezer's own responses are safe: 56, 250, 500 and 1000.
    func deezerSized(_ side: Int) -> URL {
        guard host?.hasSuffix("dzcdn.net") == true else { return self }
        return URL(string: absoluteString.replacingOccurrences(of: "1000x1000", with: "\(side)x\(side)")) ?? self
    }
}

// MARK: - Wire types

private struct ListResponse<Item: Decodable>: Decodable {
    let data: [Item]
}

private struct DeezerArtist: Decodable {
    let id: Int
    let name: String
    let pictureXl: String?
    let pictureBig: String?
    let nbFan: Int?

    var bestPhotoURL: URL? {
        for candidate in [pictureXl, pictureBig] {
            if let candidate, DeezerArtistPhotoProvider.isRealPhoto(candidate), let url = URL(string: candidate) {
                return url
            }
        }
        return nil
    }
}

private struct DeezerAlbum: Decodable {
    let title: String
}

private struct ErrorEnvelope: Decodable {
    struct Body: Decodable {
        let type: String?
        let message: String?
        let code: Int?
    }
    let error: Body
}
