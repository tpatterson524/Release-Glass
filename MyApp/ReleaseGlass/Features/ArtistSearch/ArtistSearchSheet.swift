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

struct ArtistSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ReleaseSyncEngine.self) private var syncEngine
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openURL) private var openURL

    @Query(filter: #Predicate<Artist> { $0.isFollowing == true }) private var followedArtists: [Artist]

    @State private var query = ""
    @State private var results: [ProviderArtist] = []
    @State private var isSearching = false
    @State private var followingIDs: Set<String> = []
    @State private var errorMessage: String?

    private var followedITunesIDs: Set<String> {
        Set(followedArtists.compactMap(\.itunesID))
    }

    private var followedMBIDs: Set<String> {
        Set(followedArtists.compactMap(\.musicBrainzID))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search artists on iTunes & MusicBrainz…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                if isSearching {
                    ProgressView()
                        .controlSize(.small)
                } else if !query.isEmpty {
                    Button {
                        query = ""
                        results = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            resultsContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 520, height: 420, alignment: .top)
        .task(id: query) {
            await performDebouncedSearch()
        }
    }

    @ViewBuilder
    private var resultsContent: some View {
        if let errorMessage {
            ContentUnavailableView(
                "Search Failed",
                systemImage: "exclamationmark.triangle",
                description: Text(errorMessage)
            )
        } else if results.isEmpty && !query.trimmingCharacters(in: .whitespaces).isEmpty && !isSearching {
            ContentUnavailableView.search(text: query)
        } else if results.isEmpty {
            ContentUnavailableView(
                "Follow Artists",
                systemImage: "music.mic",
                description: Text("Type an artist name above to pull their albums, EPs, singles, and upcoming releases.")
            )
        } else {
            List(results) { artist in
                HStack(spacing: 12) {
                    SearchResultAvatar(artistName: artist.name)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(artist.name)
                            .font(.headline)
                        HStack(spacing: 6) {
                            Text(artist.source == .itunes ? "iTunes" : "MusicBrainz")
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.quaternary, in: Capsule())
                            if let detail = artist.detail {
                                Text(detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    Spacer()

                    followButton(for: artist)
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    if let url = artist.profileURL {
                        openURL(url)
                    }
                }
                .help(artist.profileHelpText ?? "")
            }
            .listStyle(.inset)
        }
    }

    @ViewBuilder
    private func followButton(for artist: ProviderArtist) -> some View {
        let alreadyFollowed = (artist.source == .itunes && followedITunesIDs.contains(artist.sourceID))
            || (artist.source == .musicBrainz && followedMBIDs.contains(artist.sourceID))

        if followingIDs.contains(artist.id) {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Syncing…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else if alreadyFollowed {
            Label("Following", systemImage: "checkmark")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        } else {
            Button("Follow") {
                Task { await follow(artist) }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
    }

    private func performDebouncedSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            errorMessage = nil
            return
        }

        // Wait 350ms so we don't burn iTunes's ~20 req/min budget while typing.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }

        isSearching = true
        errorMessage = nil
        defer { isSearching = false }

        do {
            results = try await syncEngine.searchArtists(matching: trimmed)
        } catch is CancellationError {
            // Ignore cancelled typing tasks
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func follow(_ artist: ProviderArtist) async {
        followingIDs.insert(artist.id)
        defer { followingIDs.remove(artist.id) }

        do {
            try await syncEngine.followAndSync(artist)
            await environment.notifications.reconcileAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
