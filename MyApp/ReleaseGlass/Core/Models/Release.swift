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

/// How exact `Release.releaseDate` is. MusicBrainz often knows only a year or month
/// for announced releases, so "2026-09" must not display as "1 Sep 2026".
nonisolated enum DatePrecision: String, Codable, CaseIterable, Sendable {
    case unknown, year, month, day

    /// Higher is more exact. Used when merging dates from different providers.
    var rank: Int {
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

    var releaseDate: Date?
    var datePrecisionRaw: String = DatePrecision.unknown.rawValue

    var artworkURL: URL?
    /// Dominant colours sampled from the artwork, as comma-separated "#RRGGBB" values.
    /// Computed once per release and cached so the UI never re-samples images.
    var paletteCSV: String = ""
    var trackCount: Int?
    var storeURL: URL?

    // Source identities, used to merge the same release arriving from different providers.
    var itunesID: String?
    var musicBrainzReleaseGroupID: String?
    /// Normalised "artist|title" key. Stored (not computed) so it can be used in predicates.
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

    // MARK: Deduplication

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
