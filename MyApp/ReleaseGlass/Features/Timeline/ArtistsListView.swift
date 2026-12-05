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

import SwiftData
import SwiftUI

struct ArtistsListView: View {
    @Binding var showingArtistSearch: Bool

    @Environment(AppEnvironment.self) private var environment
    @Environment(ReleaseSyncEngine.self) private var syncEngine
    @Environment(\.openURL) private var openURL

    @Query(
        filter: #Predicate<Artist> { $0.isFollowing == true },
        sort: \Artist.sortName
    ) private var artists: [Artist]

    var body: some View {
        if artists.isEmpty {
            ContentUnavailableView {
                Label("No Followed Artists", systemImage: "person.2")
            } description: {
                Text("Add your favorite artists to track their upcoming albums, EPs, and singles.")
            } actions: {
                Button("Add Artist") {
                    showingArtistSearch = true
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(artists) { artist in
                        HStack(spacing: 14) {
                            let standIn = artist.coverStandIn
                            ArtistAvatar(
                                photoURL: artist.imageURL,
                                fallbackArtworkURL: standIn?.artworkURL,
                                size: 40,
                                tint: standIn?.palette.colors.first ?? .white
                            )

                            VStack(alignment: .leading, spacing: 3) {
                                Text(artist.name)
                                    .font(.headline)
                                HStack(spacing: 8) {
                                    Text("\(artist.releases?.filter { !$0.isHidden }.count ?? 0) releases")
                                    if let synced = artist.lastSyncedAt {
                                        Text("· Synced \(synced.formatted(.relative(presentation: .named)))")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if syncEngine.syncingArtistIDs.contains(artist.id) {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Button {
                                    Task {
                                        let ref = ArtistRef(
                                            id: artist.id,
                                            name: artist.name,
                                            itunesID: artist.itunesID,
                                            musicBrainzID: artist.musicBrainzID
                                        )
                                        _ = try? await syncEngine.sync(artist: ref)
                                    }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                }
                                .buttonStyle(.borderless)
                                .help("Sync \(artist.name)")
                            }

                            Button(role: .destructive) {
                                Task {
                                    try? await environment.store.unfollow(artistID: artist.id)
                                }
                            } label: {
                                Text("Unfollow")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(14)
                        .glassPlate(cornerRadius: 18)
                        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .onTapGesture(count: 2) {
                            if let url = artist.profileURL {
                                openURL(url)
                            }
                        }
                        .help(artist.profileHelpText ?? "")
                    }
                }
                .padding(12)
            }
            .scrollIndicators(.hidden)
        }
    }
}

private extension Artist {
    /// The release whose cover stands in for a missing photo: the newest one already out,
    /// or, if every release is still upcoming, whichever has artwork.
    var coverStandIn: Release? {
        let withArt = (releases ?? []).filter { !$0.isHidden && $0.artworkURL != nil }
        let now = Date.now
        let alreadyOut = withArt.filter { ($0.releaseDate ?? .distantFuture) <= now }
        return (alreadyOut.isEmpty ? withArt : alreadyOut)
            .max { ($0.releaseDate ?? .distantPast) < ($1.releaseDate ?? .distantPast) }
    }
}
