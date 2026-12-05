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

enum SidebarDestination: Hashable {
    case upcoming
    case newThisWeek
    case allReleases
    case artists

    /// Determines whether a release belongs in this sidebar section using precomputed date bounds.
    /// Upcoming is strictly future releases only; All Releases is present backwards (plus undated items).
    func includes(_ release: Release, bounds: ReleaseDateBounds) -> Bool {
        switch self {
        case .upcoming:
            release.status(using: bounds) == .upcoming
        case .newThisWeek:
            release.isNew
        case .allReleases:
            release.status(using: bounds) != .upcoming
        case .artists:
            false
        }
    }

    func includes(_ release: Release, now: Date = .now, calendar: Calendar = .current) -> Bool {
        includes(release, bounds: ReleaseDateBounds(now: now, calendar: calendar))
    }
}

struct SidebarView: View {
    @Binding var selection: SidebarDestination
    @Binding var showingArtistSearch: Bool

    @Environment(ReleaseSyncEngine.self) private var syncEngine
    @Query(filter: #Predicate<Artist> { $0.isFollowing == true }) private var followedArtists: [Artist]
    @Query(filter: #Predicate<Release> { $0.isHidden == false }) private var releases: [Release]

    /// Computes all section counts in a single pass with precomputed date bounds.
    private var sectionCounts: (upcoming: Int, new: Int, allReleases: Int) {
        let followedIDs = Set(followedArtists.map(\.id))
        let bounds = ReleaseDateBounds()
        var upcoming = 0
        var new = 0
        var all = 0

        for release in releases {
            guard let artistID = release.artist?.id, followedIDs.contains(artistID) else {
                continue
            }
            if release.isNew { new += 1 }
            if bounds.status(for: release.releaseDate, precision: release.datePrecision) == .upcoming {
                upcoming += 1
            } else {
                all += 1
            }
        }
        return (upcoming, new, all)
    }

    var body: some View {
        let counts = sectionCounts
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

            navRow(.upcoming, title: "Upcoming", symbol: "calendar", count: counts.upcoming)
            navRow(.newThisWeek, title: "New", symbol: "sparkles", count: counts.new)
            navRow(.allReleases, title: "All Releases", symbol: "square.grid.2x2", count: counts.allReleases)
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