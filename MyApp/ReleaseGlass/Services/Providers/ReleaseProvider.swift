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

enum ProviderID: String, Codable, Sendable {
    case itunes
    case musicBrainz

    func artistProfileURL(id: String) -> URL? {
        guard !id.isEmpty else { return nil }
        switch self {
        case .itunes:
            return URL(string: "https://music.apple.com/artist/\(id)")
        case .musicBrainz:
            return URL(string: "https://musicbrainz.org/artist/\(id)")
        }
    }
}

/// Plain, `Sendable` value types that cross the network/persistence boundary.
/// Providers never touch SwiftData models directly.
struct ProviderArtist: Sendable, Hashable, Identifiable {
    let source: ProviderID
    let sourceID: String
    let name: String
    let sortName: String?
    let imageURL: URL?
    /// Text to tell same-named artists apart (MusicBrainz "disambiguation" or iTunes primary genre).
    let detail: String?

    var id: String { "\(source.rawValue):\(sourceID)" }

    var profileURL: URL? {
        source.artistProfileURL(id: sourceID)
    }

    var profileHelpText: String? {
        guard profileURL != nil else { return nil }
        switch source {
        case .itunes:
            return "Double-click to open \(name) in Apple Music"
        case .musicBrainz:
            return "Double-click to open \(name) on MusicBrainz"
        }
    }
}

struct ProviderRelease: Sendable, Hashable, Identifiable {
    let source: ProviderID
    let sourceID: String
    let title: String
    let type: ReleaseType
    /// Single or EP (true) or full-length (false), from the catalog's primary classification, which
    /// `type` can hide (MusicBrainz shows a remix single as `.remix`). Nil when the catalog doesn't say.
    let isShortForm: Bool?
    let releaseDate: Date?
    let datePrecision: DatePrecision
    let artworkURL: URL?
    let trackCount: Int?
    let storeURL: URL?

    var id: String { "\(source.rawValue):\(sourceID)" }

    /// Single or EP (true), full-length (false), or unknown (nil): what the catalog said, or else
    /// what the type says.
    nonisolated var kind: Bool? { isShortForm ?? type.isShortForm }
}

protocol ReleaseProvider: Sendable {
    var id: ProviderID { get }
    func searchArtists(matching query: String) async throws -> [ProviderArtist]
    /// `sourceID` is this provider's own artist ID (an iTunes `artistId` or a MusicBrainz MBID).
    func releases(forArtistWithID sourceID: String) async throws -> [ProviderRelease]
}

enum ProviderError: LocalizedError, Sendable {
    case missingContact
    case badURL
    case rateLimited(retryAfter: TimeInterval?)
    case http(status: Int, message: String?)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .missingContact:
            "MusicBrainz requires a contact email or URL. Add one in Settings (⌘,)."
        case .badURL:
            "Could not build the request URL."
        case .rateLimited(let retryAfter):
            retryAfter.map { "Rate limited. Try again in about \(Int($0)) seconds." } ?? "Rate limited. Try again shortly."
        case .http(let status, let message):
            "Request failed (\(status)). \(message ?? "")"
        case .decoding(let detail):
            "Unexpected response format: \(detail)"
        }
    }
}

// MARK: - Shared helpers

enum HTTP {
    static func data(for request: URLRequest, session: URLSession) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ProviderError.http(status: -1, message: "No HTTP response.")
        }
        return (data, http)
    }
}

extension URL {
    /// Builds `base?name=value&...`, percent-encoding every value down to unreserved characters
    /// (URLComponents leaves characters like `+` and `&` ambiguous in query values).
    static func providerURL(_ base: String, query: [(String, String)]) -> URL? {
        let unreserved = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
        )
        let pairs = query.compactMap { name, value -> String? in
            guard let encoded = value.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
            return "\(name)=\(encoded)"
        }
        return URL(string: pairs.isEmpty ? base : base + "?" + pairs.joined(separator: "&"))
    }
}

/// Parses ISO timestamps (`2026-09-05T07:00:00Z`) and partial dates (`2026`, `2026-09`, `2026-09-05`).
/// Stored at local noon so a calendar date never slips a day across time zones or DST changes.
enum PartialDate {
    static func parse(_ string: String?) -> (date: Date, precision: DatePrecision)? {
        guard let string, !string.isEmpty else { return nil }
        // Strip any ISO-8601 time suffix (e.g., iTunes returns "2026-09-05T07:00:00Z")
        let dateOnly = string.split(separator: "T").first.map(String.init) ?? string
        let parts = dateOnly.split(separator: "-").compactMap { Int($0) }
        guard let year = parts.first, (1...9999).contains(year) else { return nil }

        let month = parts.count > 1 ? parts[1] : 1
        let day = parts.count > 2 ? parts[2] : 1
        let precision: DatePrecision = parts.count >= 3 ? .day : (parts.count == 2 ? .month : .year)

        let components = DateComponents(year: year, month: month, day: day, hour: 12)
        guard let date = Calendar.current.date(from: components) else { return nil }
        return (date, precision)
    }
}