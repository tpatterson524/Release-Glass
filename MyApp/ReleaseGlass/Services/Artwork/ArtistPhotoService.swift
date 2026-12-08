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

/// Looks up photos for followed artists that don't have one yet. Call `refreshMissingPhotos()`
/// after a sync finishes (and after following a new artist). Safe to call often: artists are
/// only re-checked after `recheckInterval`, and lookups are throttled.
actor ArtistPhotoService {
    private let store: ReleaseStore
    private let deezer: DeezerArtistPhotoProvider
    private var isRefreshing = false

    init(store: ReleaseStore, deezer: DeezerArtistPhotoProvider = DeezerArtistPhotoProvider()) {
        self.store = store
        self.deezer = deezer
    }

    /// - Returns: How many artists gained a photo.
    @discardableResult
    func refreshMissingPhotos(recheckInterval: TimeInterval = 30 * 24 * 3600) async -> Int {
        // Actor methods can interleave at each await, so ignore a call made while one is running.
        guard !isRefreshing else { return 0 }
        isRefreshing = true
        defer { isRefreshing = false }

        let cutoff = Date.now.addingTimeInterval(-recheckInterval)
        guard let requests = try? await store.photoRequests(recheckingBefore: cutoff) else { return 0 }

        var gained = 0
        for request in requests {
            if Task.isCancelled { break }
            do {
                let photo = try await deezer.photo(
                    forArtistNamed: request.name,
                    knownReleaseTitles: request.releaseTitles
                )
                try await store.setPhoto(photo, forArtist: request.artistID)
                if photo != nil { gained += 1 }
            } catch {
                // Network or rate-limit trouble: leave the artist unchecked so the next sync retries.
                continue
            }
        }
        return gained
    }
}
