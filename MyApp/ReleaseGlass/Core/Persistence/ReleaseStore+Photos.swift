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

struct PhotoLookupRequest: Sendable {
    let artistID: UUID
    let name: String
    let releaseTitles: [String]
}

extension ReleaseStore {
    /// Followed artists due for a photo lookup: never checked, or last checked before `cutoff`.
    /// Artists with no known releases are skipped, since a photo match can't be verified without titles,
    /// and they stay "never checked" so they're picked up after their first sync.
    func photoRequests(recheckingBefore cutoff: Date) throws -> [PhotoLookupRequest] {
        let followed = try modelContext.fetch(
            FetchDescriptor<Artist>(predicate: #Predicate { $0.isFollowing == true })
        )
        return followed.compactMap { artist -> PhotoLookupRequest? in
            let titles = (artist.releases ?? []).map(\.title)
            guard !titles.isEmpty else { return nil }
            if let checked = artist.photoCheckedAt, checked > cutoff { return nil }
            return PhotoLookupRequest(artistID: artist.id, name: artist.name, releaseTitles: titles)
        }
    }

    /// Saves a photo URL (or just records that we looked and found nothing).
    func setPhoto(_ photo: ArtistPhoto?, forArtist artistID: UUID) throws {
        var descriptor = FetchDescriptor<Artist>(predicate: #Predicate { $0.id == artistID })
        descriptor.fetchLimit = 1
        guard let artist = try modelContext.fetch(descriptor).first else { throw StoreError.artistNotFound }

        if let photo {
            artist.imageURL = photo.url
            artist.photoSourceRaw = photo.source.rawValue
        }
        artist.photoCheckedAt = .now
        try modelContext.save()
    }
}
