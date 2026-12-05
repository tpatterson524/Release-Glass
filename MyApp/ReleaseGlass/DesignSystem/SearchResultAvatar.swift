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

import SwiftUI

/// Remembers preview-photo lookups for the session, including "nothing found", so typing and
/// retyping a search doesn't repeat requests. Errors (offline, rate limit) aren't remembered.
actor SearchPhotoCache {
    static let shared = SearchPhotoCache()

    private var results: [String: URL?] = [:]
    private let provider = DeezerArtistPhotoProvider()

    func url(forArtistNamed name: String) async -> URL? {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let cached = results[key] { return cached }

        guard let found = try? await provider.previewPhotoURL(forArtistNamed: name) else { return nil }
        results[key] = .some(found)
        return found
    }
}

/// The avatar for a row in the artist search sheet: a mic placeholder, replaced by a Deezer photo
/// when exactly one Deezer artist has this name. The lookup is cancelled if the row scrolls away.
struct SearchResultAvatar: View {
    let artistName: String
    var size: CGFloat = 40

    @State private var photoURL: URL?

    var body: some View {
        ArtistAvatar(photoURL: photoURL, fallbackArtworkURL: nil, size: size)
            .task(id: artistName) {
                photoURL = await SearchPhotoCache.shared.url(forArtistNamed: artistName)
            }
    }
}
