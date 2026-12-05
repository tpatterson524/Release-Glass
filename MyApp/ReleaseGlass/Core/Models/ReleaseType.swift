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

/// The kind of release. Stored on `Release` as a raw string (`typeRaw`) so SwiftData
/// predicates and CloudKit sync stay simple; use `Release.type` for the typed value.
enum ReleaseType: String, Codable, CaseIterable, Identifiable, Sendable {
    case album, ep, single, compilation, live, soundtrack, remix, mixtape, other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .album: "Album"
        case .ep: "EP"
        case .single: "Single"
        case .compilation: "Compilation"
        case .live: "Live"
        case .soundtrack: "Soundtrack"
        case .remix: "Remix"
        case .mixtape: "Mixtape"
        case .other: "Other"
        }
    }

    var symbolName: String {
        switch self {
        case .album: "opticaldisc"
        case .ep: "music.note.list"
        case .single: "music.note"
        case .compilation: "square.stack"
        case .live: "mic"
        case .soundtrack: "film"
        case .remix: "waveform.path"
        case .mixtape: "recordingtape"
        case .other: "questionmark.circle"
        }
    }

    /// Whether this type alone says the release is a single or EP (true) or a full-length album (false).
    ///
    /// Live, remix, compilation, soundtrack and mixtape come from MusicBrainz's secondary types, which
    /// say nothing about length (a live EP, a remix single), so they give nil, as does `.other`.
    /// Matching prefers the catalogs' own classification (`ProviderRelease.isShortForm`) and falls back
    /// to this.
    nonisolated var isShortForm: Bool? {
        switch self {
        case .single, .ep: true
        case .album: false
        case .compilation, .live, .soundtrack, .remix, .mixtape, .other: nil
        }
    }

    /// Single or EP (true) or album (false) from a MusicBrainz primary type, whatever its secondary types.
    nonisolated static func isShortForm(musicBrainzPrimary primary: String?) -> Bool? {
        switch primary?.lowercased() {
        case "single", "ep": true
        case "album": false
        default: nil
        }
    }

    /// Lower values sort first when grouping a day's releases.
    var sortPriority: Int {
        switch self {
        case .album: 0
        case .ep: 1
        case .single: 2
        case .mixtape: 3
        case .compilation: 4
        case .live: 5
        case .soundtrack: 6
        case .remix: 7
        case .other: 8
        }
    }

    /// Maps MusicBrainz release-group types. Secondary types (Live, Compilation, ...)
    /// take precedence over the primary type, matching how MusicBrainz displays them.
    init(musicBrainzPrimary primary: String?, secondary: [String] = []) {
        let secondary = Set(secondary.map { $0.lowercased() })
        if secondary.contains("compilation") {
            self = .compilation
        } else if secondary.contains("soundtrack") {
            self = .soundtrack
        } else if secondary.contains("live") {
            self = .live
        } else if secondary.contains("remix") || secondary.contains("dj-mix") {
            self = .remix
        } else if secondary.contains("mixtape/street") {
            self = .mixtape
        } else {
            switch primary?.lowercased() {
            case "album": self = .album
            case "ep": self = .ep
            case "single": self = .single
            default: self = .other
            }
        }
    }
}
