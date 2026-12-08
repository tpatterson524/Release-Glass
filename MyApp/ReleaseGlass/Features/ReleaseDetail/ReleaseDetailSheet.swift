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

struct ReleaseDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment
    @Bindable var release: Release

    var body: some View {
        ZStack {
            AmbientBackdrop(palette: release.palette)

            VStack(alignment: .leading, spacing: 20) {
                header

                Divider()
                    .overlay(.white.opacity(0.18))

                metadataGrid

                Spacer()

                actionBar
            }
            .padding(24)
            .glassPlate(cornerRadius: 24)
            .padding(16)
        }
        .frame(width: 500, height: 460)
        .task(id: release.id) {
            guard release.spotifyURL == nil else { return }
            if let resolved = await SpotifyLinkService().resolveSpotifyURL(
                releaseGroupID: release.musicBrainzReleaseGroupID,
                artistName: release.artist?.name,
                releaseTitle: release.title
            ) {
                release.spotifyURL = resolved
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 18) {
            artwork
                .frame(width: 124, height: 124)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Label(release.type.displayName, systemImage: release.type.symbolName)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.18), in: Capsule())

                    statusBadge
                }

                Text(release.title)
                    .font(.title2.weight(.bold))
                    .lineLimit(2)

                HStack(spacing: 8) {
                    if let artist = release.artist {
                        ArtistAvatar(
                            photoURL: artist.imageURL,
                            fallbackArtworkURL: release.artworkURL,
                            size: 24,
                            tint: release.palette.colors.first ?? .white
                        )

                        Text(artist.name)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        if artist.isFollowing {
                            Button(role: .destructive) {
                                Task {
                                    try? await environment.store.unfollow(artistID: artist.id)
                                    await environment.notifications.reconcileAll()
                                    dismiss()
                                }
                            } label: {
                                Text("Unfollow")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .help("Stop tracking \(artist.name)")
                        }
                    } else {
                        Text("Unknown Artist")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if !release.palette.hexes.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(release.palette.hexes, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 11, height: 11)
                                .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 0.5))
                        }
                    }
                    .padding(.top, 4)
                }
            }

            Spacer(minLength: 0)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        let status = release.status()
        let label: String = switch status {
        case .today: "Out Today"
        case .upcoming: "Upcoming"
        case .tba: "Date TBA"
        case .released: "Released"
        }

        Text(label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                (status == .today || status == .upcoming ? Color.cyan.opacity(0.28) : Color.white.opacity(0.12)),
                in: Capsule()
            )
    }

    private var artwork: some View {
        // Lock the base shape to 1:1 and center-crop inside the overlay so non-square covers
        // clip cleanly to the 124x124 frame instead of spilling over adjacent header text.
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(
                LinearGradient(
                    colors: release.palette.colors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let url = release.artworkURL {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image
                                .resizable()
                                .scaledToFill()
                        } else {
                            Image(systemName: release.type.symbolName)
                                .font(.largeTitle)
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                } else {
                    Image(systemName: release.type.symbolName)
                        .font(.largeTitle)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
    }

    // MARK: Metadata

    private var metadataGrid: some View {
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 12) {
            GridRow {
                fieldLabel("Release Date")
                HStack(spacing: 8) {
                    Text(release.releaseDateLabel)
                        .fontWeight(.medium)
                    Text("(\(precisionLabel))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            GridRow {
                fieldLabel("Track Count")
                Text(release.trackCount.map { "\($0) \($0 == 1 ? "track" : "tracks")" } ?? "Not reported")
            }

            GridRow {
                fieldLabel("Catalog Sources")
                HStack(spacing: 6) {
                    sourcePill(
                        name: "iTunes",
                        active: release.itunesID != nil,
                        idText: release.itunesID
                    )
                    sourcePill(
                        name: "MusicBrainz",
                        active: release.musicBrainzReleaseGroupID != nil,
                        idText: release.musicBrainzReleaseGroupID.map { String($0.prefix(8)) + "…" }
                    )
                }
            }

            GridRow {
                fieldLabel("Last Updated")
                Text(release.lastUpdatedAt.formatted(date: .abbreviated, time: .shortened))
                    .foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
    }

    private var precisionLabel: String {
        switch release.datePrecision {
        case .day: "Exact day"
        case .month: "Month precision"
        case .year: "Year precision"
        case .unknown: "Unconfirmed"
        }
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .foregroundStyle(.secondary)
            .frame(width: 115, alignment: .leading)
    }

    private func sourcePill(name: String, active: Bool, idText: String?) -> some View {
        HStack(spacing: 4) {
            Image(systemName: active ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(active ? .green : .secondary)
            Text(name)
                .fontWeight(.medium)
            if let idText {
                Text(idText)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.white.opacity(active ? 0.16 : 0.07), in: Capsule())
    }

    // MARK: Actions

    private var actionBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let spotifyURL = release.spotifyDestinationURL {
                Link(destination: spotifyURL) {
                    Label("Open in Spotify", systemImage: "arrow.up.right.square")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            HStack(spacing: 0) {
                if let storeURL = release.storeURL {
                    Link(destination: storeURL) {
                        Label(
                            release.itunesID != nil ? "Open in Apple Music" : "Open on MusicBrainz",
                            systemImage: "arrow.up.right.square"
                        )
                    }
                    .buttonStyle(.bordered)
                    .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 0)
                }

                Button {
                    release.isNew.toggle()
                } label: {
                    Label(release.isNew ? "Mark as Seen" : "Mark as New", systemImage: "sparkles")
                }
                .buttonStyle(.bordered)
                .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 0)

                Button(role: .destructive) {
                    release.isHidden = true
                    dismiss()
                } label: {
                    Label("Hide", systemImage: "eye.slash")
                }
                .buttonStyle(.bordered)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }
}