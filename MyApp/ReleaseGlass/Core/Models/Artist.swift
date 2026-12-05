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
    var photoSourceRaw: String?
    var photoCheckedAt: Date?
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
