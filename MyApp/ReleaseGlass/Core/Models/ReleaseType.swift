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
