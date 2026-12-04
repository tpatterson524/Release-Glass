import SwiftData
import SwiftUI

struct ArtistSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ReleaseSyncEngine.self) private var syncEngine
    @Environment(AppEnvironment.self) private var environment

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
                        ZStack {
                            Circle()
                                .fill(.quaternary)
                                .frame(width: 38, height: 38)
                            Image(systemName: "music.mic")
                                .foregroundStyle(.secondary)
                        }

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
                }
                .listStyle(.inset)
            }
        }
        .frame(width: 520, height: 420)
        .task(id: query) {
            await performDebouncedSearch()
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
