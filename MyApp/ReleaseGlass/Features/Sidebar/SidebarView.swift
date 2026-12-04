//
// Release Glass: a native macOS music discography and upcoming-release tracker.
// Copyright (C) 2026 Theo Patterson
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

enum SidebarDestination: Hashable {
    case upcoming
    case newThisWeek
    case allReleases
    case artists
}

struct SidebarView: View {
    @Binding var selection: SidebarDestination
    @Binding var showingArtistSearch: Bool

    @Environment(ReleaseSyncEngine.self) private var syncEngine
    @Query(filter: #Predicate<Artist> { $0.isFollowing == true }) private var followedArtists: [Artist]
    @Query(filter: #Predicate<Release> { $0.isHidden == false }) private var releases: [Release]

    private var upcomingCount: Int {
        releases.filter {
            let status = $0.status()
            return status == .upcoming || status == .today || status == .tba
        }.count
    }

    private var newCount: Int {
        releases.filter(\.isNew).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Release Glass")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button {
                    showingArtistSearch = true
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .help("Follow an artist (⌘N)")
            }
            .padding(.bottom, 8)

            navRow(.upcoming, title: "Upcoming", symbol: "calendar", count: upcomingCount)
            navRow(.newThisWeek, title: "New", symbol: "sparkles", count: newCount)
            navRow(.allReleases, title: "All Releases", symbol: "square.grid.2x2", count: releases.count)
            navRow(.artists, title: "Artists", symbol: "person.2", count: followedArtists.count)

            Spacer()

            Divider()
                .overlay(.white.opacity(0.15))

            VStack(alignment: .leading, spacing: 6) {
                if let error = syncEngine.lastSyncError {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }

                HStack {
                    Button {
                        Task { await syncEngine.syncAll() }
                    } label: {
                        HStack(spacing: 6) {
                            if syncEngine.isSyncing {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text(syncEngine.isSyncing ? "Syncing…" : "Sync Now")
                        }
                        .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderless)
                    .disabled(syncEngine.isSyncing || followedArtists.isEmpty)

                    Spacer()

                    if let last = syncEngine.lastSyncedAt {
                        Text(last, style: .relative)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.top, 4)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassPlate(cornerRadius: 28)
    }

    private func navRow(_ item: SidebarDestination, title: String, symbol: String, count: Int) -> some View {
        let isSelected = selection == item
        return Button {
            withAnimation(.smooth(duration: 0.2)) {
                selection = item
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .frame(width: 18)
                Text(title)
                    .fontWeight(isSelected ? .semibold : .regular)
                Spacer()
                if count > 0 {
                    Text("\(count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.white.opacity(isSelected ? 0.22 : 0.10), in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.white.opacity(isSelected ? 0.18 : 0.0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}