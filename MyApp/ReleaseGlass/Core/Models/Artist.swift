import Foundation
import SwiftData

/// An artist the user follows.
///
/// Stored locally only (see `Persistence.makeContainer`). The shape is still CloudKit-friendly
/// (defaults everywhere, optional relationships, no `.unique`), which costs nothing and keeps
/// iCloud sync possible later. Deduplicate by looking up `itunesID` / `musicBrainzID` before inserting.
@Model
final class Artist {
    var id: UUID = UUID()
    var name: String = ""
    var sortName: String = ""

    // Cross-source identity. iTunes supplies catalog discographies and 1000x1000 artwork;
    // MusicBrainz supplies canonical MBIDs, release-group types, and announced future dates.
    var itunesID: String?
    var musicBrainzID: String?

    var imageURL: URL?
    var isFollowing: Bool = true
    var notificationsEnabled: Bool = true
    var followedAt: Date = Date.now
    var lastSyncedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \Release.artist)
    var releases: [Release]? = []

    init(
        name: String,
        sortName: String? = nil,
        itunesID: String? = nil,
        musicBrainzID: String? = nil,
        imageURL: URL? = nil
    ) {
        self.name = name
        self.sortName = sortName ?? name
        self.itunesID = itunesID
        self.musicBrainzID = musicBrainzID
        self.imageURL = imageURL
    }
}