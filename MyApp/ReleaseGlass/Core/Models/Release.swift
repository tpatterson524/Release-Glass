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

#if canImport(AppKit)
import AppKit
#endif
import Foundation
import SwiftData

/// How exact `Release.releaseDate` is. MusicBrainz often knows only a year or month
/// for announced releases, so "2026-09" must not display as "1 Sep 2026".
nonisolated enum DatePrecision: String, Codable, CaseIterable, Sendable {
    case unknown, year, month, day

    /// Higher is more exact. Used when merging dates from different providers.
    nonisolated var rank: Int {
        switch self {
        case .unknown: 0
        case .year: 1
        case .month: 2
        case .day: 3
        }
    }
}

nonisolated enum ReleaseStatus: Sendable {
    case tba        // no date yet
    case upcoming   // date (or month/year) is strictly in the future
    case today      // exact day, and it is today
    case released
}

/// Filter mode for matching releases by exact release date or date range.
nonisolated enum ReleaseDateFilterMode: String, CaseIterable, Identifiable, Sendable {
    case any
    case onDate
    case dateRange

    var id: String { rawValue }

    var label: String {
        switch self {
        case .any: "Any Date"
        case .onDate: "On Date"
        case .dateRange: "Date Range"
        }
    }
}

/// User-selected date filter applied alongside text search in release views.
nonisolated struct ReleaseDateFilter: Equatable, Sendable {
    var mode: ReleaseDateFilterMode = .any
    var exactDate: Date = .now
    var startDate: Date = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
    var endDate: Date = .now

    var isActive: Bool { mode != .any }

    var summaryLabel: String {
        switch mode {
        case .any:
            return "Filter by release date"
        case .onDate:
            return "On \(exactDate.formatted(date: .abbreviated, time: .omitted))"
        case .dateRange:
            let lower = min(startDate, endDate)
            let upper = max(startDate, endDate)
            return "\(lower.formatted(date: .abbreviated, time: .omitted)) – \(upper.formatted(date: .abbreviated, time: .omitted))"
        }
    }

    func matches(_ releaseDate: Date?, precision: DatePrecision, calendar: Calendar = .current) -> Bool {
        switch mode {
        case .any:
            return true
        case .onDate:
            guard let releaseDate else { return false }
            switch precision {
            case .day, .unknown:
                return calendar.isDate(releaseDate, inSameDayAs: exactDate)
            case .month:
                let r = calendar.dateComponents([.year, .month], from: releaseDate)
                let t = calendar.dateComponents([.year, .month], from: exactDate)
                return r.year == t.year && r.month == t.month
            case .year:
                return calendar.component(.year, from: releaseDate) == calendar.component(.year, from: exactDate)
            }
        case .dateRange:
            guard let releaseDate else { return false }
            let lower = calendar.startOfDay(for: min(startDate, endDate))
            let upperDay = calendar.startOfDay(for: max(startDate, endDate))
            guard let upperExclusive = calendar.date(byAdding: .day, value: 1, to: upperDay) else {
                return false
            }
            switch precision {
            case .day, .unknown:
                return releaseDate >= lower && releaseDate < upperExclusive
            case .month:
                guard let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: releaseDate)),
                      let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthStart) else {
                    return false
                }
                return nextMonth > lower && monthStart < upperExclusive
            case .year:
                guard let yearStart = calendar.date(from: calendar.dateComponents([.year], from: releaseDate)),
                      let nextYear = calendar.date(byAdding: .year, value: 1, to: yearStart) else {
                    return false
                }
                return nextYear > lower && yearStart < upperExclusive
            }
        }
    }
}

/// Precomputed calendar boundaries so filtering thousands of releases avoids per-item `Calendar` math.
nonisolated struct ReleaseDateBounds: Sendable {
    let todayStart: Date
    let tomorrowStart: Date
    let nextMonthStart: Date
    let nextYearStart: Date

    init(now: Date = .now, calendar: Calendar = .current) {
        let todayStart = calendar.startOfDay(for: now)
        self.todayStart = todayStart
        self.tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart

        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: todayStart)) ?? todayStart
        self.nextMonthStart = calendar.date(byAdding: .month, value: 1, to: monthStart) ?? tomorrowStart

        let yearStart = calendar.date(from: calendar.dateComponents([.year], from: todayStart)) ?? todayStart
        self.nextYearStart = calendar.date(byAdding: .year, value: 1, to: yearStart) ?? tomorrowStart
    }

    func status(for releaseDate: Date?, precision: DatePrecision) -> ReleaseStatus {
        guard let releaseDate else { return .tba }
        switch precision {
        case .month:
            return releaseDate >= nextMonthStart ? .upcoming : .released
        case .year:
            return releaseDate >= nextYearStart ? .upcoming : .released
        case .day, .unknown:
            if releaseDate >= tomorrowStart { return .upcoming }
            if releaseDate >= todayStart { return .today }
            return .released
        }
    }
}

/// One release (album, EP, single, ...) by a followed artist.
///
/// Enum-like values are persisted as raw strings and exposed through typed computed
/// properties; predicates on raw strings are reliable, predicates on enums are not.
/// Insert a `Release` into a `ModelContext` before wiring up `artist`.
@Model
final class Release {
    var id: UUID = UUID()
    var title: String = ""
    var typeRaw: String = ReleaseType.album.rawValue
    /// Single or EP (true) or full-length (false), as the catalogs classify it (see
    /// `ProviderRelease.isShortForm`). Nil for releases saved before this was recorded.
    var isShortForm: Bool?

    var releaseDate: Date?
    var datePrecisionRaw: String = DatePrecision.unknown.rawValue

    var artworkURL: URL?
    /// Dominant colours sampled from the artwork, as comma-separated "#RRGGBB" values.
    /// Computed once per release and cached so the UI never re-samples images.
    var paletteCSV: String = ""
    var trackCount: Int?
    var storeURL: URL?
    /// Direct Spotify album URL resolved via MusicBrainz URL relationships during sync.
    var spotifyURL: URL?

    // Source identities, used to merge the same release arriving from different providers.
    var itunesID: String?
    var musicBrainzReleaseGroupID: String?
    /// Normalised "artist|title" key, for matching the same release from different catalogs.
    /// A single and an album can share it, so `ReleaseStore` also checks IDs and kind before merging.
    var dedupeKey: String = ""

    // User and sync state
    var firstSeenAt: Date = Date.now
    var lastUpdatedAt: Date = Date.now
    var isNew: Bool = true
    var isHidden: Bool = false
    var notifiedAt: Date?

    var artist: Artist?

    init(
        title: String,
        artistName: String,
        type: ReleaseType = .album,
        releaseDate: Date? = nil,
        datePrecision: DatePrecision = .day,
        artworkURL: URL? = nil
    ) {
        self.title = title
        self.typeRaw = type.rawValue
        self.releaseDate = releaseDate
        self.datePrecisionRaw = (releaseDate == nil ? DatePrecision.unknown : datePrecision).rawValue
        self.artworkURL = artworkURL
        self.dedupeKey = Release.makeDedupeKey(artistName: artistName, title: title)
    }

    // MARK: Typed accessors

    var type: ReleaseType {
        get { ReleaseType(rawValue: typeRaw) ?? .other }
        set { typeRaw = newValue.rawValue }
    }

    var datePrecision: DatePrecision {
        get { DatePrecision(rawValue: datePrecisionRaw) ?? .unknown }
        set { datePrecisionRaw = newValue.rawValue }
    }

    // MARK: Derived state

    /// Direct Spotify album link when resolved, falling back to a pre-filled Spotify search.
    /// Prefers the native `spotify:` URI scheme when Spotify.app is installed on macOS.
    var spotifyDestinationURL: URL? {
        let useDesktopApp = Self.isSpotifyAppInstalled

        if let spotifyURL {
            if useDesktopApp,
               let albumID = spotifyURL.pathComponents.last,
               !albumID.isEmpty,
               albumID != "album",
               let appURI = URL(string: "spotify:album:\(albumID)") {
                return appURI
            }
            return spotifyURL
        }

        let query = [artist?.name, title]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !query.isEmpty else { return nil }

        if useDesktopApp,
           let encodedSearch = query.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           let appSearchURI = URL(string: "spotify:search:\(encodedSearch)") {
            return appSearchURI
        }

        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
            return nil
        }
        return URL(string: "https://open.spotify.com/search/\(encoded)")
    }

    private static var isSpotifyAppInstalled: Bool {
        #if canImport(AppKit)
        guard let probe = URL(string: "spotify:album:0") else { return false }
        return NSWorkspace.shared.urlForApplication(toOpen: probe) != nil
        #else
        return false
        #endif
    }

    func status(now: Date = .now, calendar: Calendar = .current) -> ReleaseStatus {
        ReleaseDateBounds(now: now, calendar: calendar).status(for: releaseDate, precision: datePrecision)
    }

    func status(using bounds: ReleaseDateBounds) -> ReleaseStatus {
        bounds.status(for: releaseDate, precision: datePrecision)
    }

    var releaseDateLabel: String {
        guard let releaseDate else { return "TBA" }
        switch datePrecision {
        case .year: return releaseDate.formatted(.dateTime.year())
        case .month: return releaseDate.formatted(.dateTime.month(.wide).year())
        case .day, .unknown: return releaseDate.formatted(.dateTime.day().month(.abbreviated).year())
        }
    }

    // MARK: Search & Date Filtering

    /// Matches a release against the active date filter and free-text query
    /// (supporting artist name, release title, formatted/ISO release dates, and typed year ranges like "2024-2026").
    func matches(
        searchQuery: String,
        dateFilter: ReleaseDateFilter,
        calendar: Calendar = .current
    ) -> Bool {
        guard dateFilter.matches(releaseDate, precision: datePrecision, calendar: calendar) else {
            return false
        }

        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }

        if title.localizedStandardContains(query) { return true }
        if artist?.name.localizedStandardContains(query) == true { return true }
        if releaseDateLabel.localizedStandardContains(query) { return true }

        if let releaseDate {
            // Support typed year ranges such as "2024-2026" or "2024 to 2026"
            if let yearRange = Self.parseYearRange(from: query) {
                let releaseYear = calendar.component(.year, from: releaseDate)
                if yearRange.contains(releaseYear) { return true }
            }

            let isoDate = releaseDate.formatted(.iso8601.year().month().day())
            if isoDate.localizedStandardContains(query) { return true }

            let fullDate = releaseDate.formatted(.dateTime.month(.wide).day().year())
            if fullDate.localizedStandardContains(query) { return true }

            let numericDate = releaseDate.formatted(.dateTime.month(.defaultDigits).day(.defaultDigits).year())
            if numericDate.localizedStandardContains(query) { return true }
        }

        return false
    }

    private static func parseYearRange(from query: String) -> ClosedRange<Int>? {
        let normalized = query
            .replacingOccurrences(of: " to ", with: "-", options: .caseInsensitive)
            .replacingOccurrences(of: "..", with: "-")
            .replacingOccurrences(of: "–", with: "-")
        let parts = normalized
            .split(separator: "-")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2,
              parts[0].count == 4,
              parts[1].count == 4,
              let startYear = Int(parts[0]),
              let endYear = Int(parts[1]) else {
            return nil
        }
        return min(startYear, endYear)...max(startYear, endYear)
    }

    // MARK: Deduplication

    /// This release's ID in `source`'s catalog, if that catalog has supplied it.
    func sourceID(for source: ProviderID) -> String? {
        switch source {
        case .itunes: itunesID
        case .musicBrainz: musicBrainzReleaseGroupID
        }
    }

    /// Single or EP (true), full-length (false), or unknown (nil): what the catalogs said, or else what
    /// the type says.
    nonisolated var kind: Bool? { isShortForm ?? type.isShortForm }

    /// Whether two kinds could be the same release: equal, or either unknown.
    nonisolated static func kindsMatch(_ a: Bool?, _ b: Bool?) -> Bool {
        guard let a, let b else { return true }
        return a == b
    }

    /// Folds case, diacritics, punctuation and Apple-style " - Single" / " - EP" title suffixes,
    /// so the same release from two providers produces the same key.
    static func makeDedupeKey(artistName: String, title: String) -> String {
        normalisedKey(artistName) + "|" + normalisedKey(title)
    }

    /// Lowercased, diacritic-free, alphanumerics only. Also used to compare artist names across providers.
    static func normalisedKey(_ text: String) -> String {
        var folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        for suffix in [" - single", " - ep"] where folded.hasSuffix(suffix) {
            folded.removeLast(suffix.count)
        }
        var result = ""
        result.unicodeScalars.append(
            contentsOf: folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        )
        return result
    }
}