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

#if canImport(AppKit)
import AppKit
#endif
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

enum SidebarDestination: String, CaseIterable, Codable, Hashable, Identifiable {
    case upcoming
    case newThisWeek
    case allReleases
    case artists

    var id: String { rawValue }

    var title: String {
        switch self {
        case .upcoming: "Upcoming"
        case .newThisWeek: "New"
        case .allReleases: "All Releases"
        case .artists: "Artists"
        }
    }

    var symbol: String {
        switch self {
        case .upcoming: "calendar"
        case .newThisWeek: "sparkles"
        case .allReleases: "square.grid.2x2"
        case .artists: "person.2"
        }
    }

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

    @AppStorage("sidebarDestinationOrder") private var storedOrderRaw: String = ""
    @State private var orderedDestinations: [SidebarDestination] = SidebarDestination.allCases
    @State private var draggingItem: SidebarDestination?
    @State private var hoveredItem: SidebarDestination?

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

    private func count(for item: SidebarDestination, using counts: (upcoming: Int, new: Int, allReleases: Int)) -> Int {
        switch item {
        case .upcoming: counts.upcoming
        case .newThisWeek: counts.new
        case .allReleases: counts.allReleases
        case .artists: followedArtists.count
        }
    }

    private func loadStoredOrder() {
        let parsed = storedOrderRaw
            .split(separator: ",")
            .compactMap { SidebarDestination(rawValue: String($0)) }

        var result: [SidebarDestination] = []
        for item in parsed where !result.contains(item) {
            result.append(item)
        }
        for item in SidebarDestination.allCases where !result.contains(item) {
            result.append(item)
        }
        orderedDestinations = result
    }

    private func persistOrder(_ items: [SidebarDestination]) {
        storedOrderRaw = items.map(\.rawValue).joined(separator: ",")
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

            VStack(alignment: .leading, spacing: 6) {
                ForEach(orderedDestinations) { item in
                    navRow(item, count: count(for: item, using: counts))
                        .opacity(draggingItem == item ? 0.55 : 1.0)
                        .onDrag {
                            draggingItem = item
                            return NSItemProvider(object: item.rawValue as NSString)
                        } preview: {
                            navRowPreview(item, count: count(for: item, using: counts))
                        }
                        .onDrop(
                            of: [UTType.text],
                            delegate: SidebarReorderDropDelegate(
                                targetItem: item,
                                items: $orderedDestinations,
                                draggingItem: $draggingItem,
                                onReorder: persistOrder
                            )
                        )
                }
            }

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
        .onAppear {
            loadStoredOrder()
        }
    }

    private func navRow(_ item: SidebarDestination, count: Int) -> some View {
        let isSelected = selection == item
        let isHoveredOrDragging = hoveredItem == item || draggingItem == item

        return Button {
            withAnimation(.smooth(duration: 0.2)) {
                selection = item
            }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    if isHoveredOrDragging {
                        ReorderHandleIcon()
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    } else {
                        Image(systemName: item.symbol)
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    }
                }
                .frame(width: 18, height: 18)
                .animation(.smooth(duration: 0.16), value: isHoveredOrDragging)

                Text(item.title)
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
                    .fill(.white.opacity(isSelected ? 0.18 : (hoveredItem == item ? 0.08 : 0.0)))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredItem = hovering ? item : (hoveredItem == item ? nil : hoveredItem)
            #if canImport(AppKit)
            if hovering {
                NSCursor.openHand.push()
            } else {
                NSCursor.pop()
            }
            #endif
        }
        .help("Click to view \(item.title), or drag to reorder")
    }

    private func navRowPreview(_ item: SidebarDestination, count: Int) -> some View {
        HStack(spacing: 10) {
            ReorderHandleIcon()
                .frame(width: 18, height: 18)
            Text(item.title)
                .fontWeight(.semibold)
            if count > 0 {
                Text("\(count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.white.opacity(0.18), in: Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Custom reorder glyph matching three horizontal bars flanked by up/down triangles.
private struct ReorderHandleIcon: View {
    var body: some View {
        VStack(spacing: 1.5) {
            Image(systemName: "arrowtriangle.up.fill")
                .font(.system(size: 4.5, weight: .bold))

            VStack(spacing: 2) {
                Capsule().frame(width: 12, height: 1.5)
                Capsule().frame(width: 12, height: 1.5)
                Capsule().frame(width: 12, height: 1.5)
            }

            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 4.5, weight: .bold))
        }
        .foregroundStyle(.secondary)
    }
}

private struct SidebarReorderDropDelegate: DropDelegate {
    let targetItem: SidebarDestination
    @Binding var items: [SidebarDestination]
    @Binding var draggingItem: SidebarDestination?
    let onReorder: ([SidebarDestination]) -> Void

    func dropEntered(info: DropInfo) {
        guard let draggingItem,
              draggingItem != targetItem,
              let fromIndex = items.firstIndex(of: draggingItem),
              let toIndex = items.firstIndex(of: targetItem) else {
            return
        }

        withAnimation(.snappy(duration: 0.24)) {
            items.move(
                fromOffsets: IndexSet(integer: fromIndex),
                toOffset: toIndex > fromIndex ? toIndex + 1 : toIndex
            )
        }
        onReorder(items)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingItem = nil
        onReorder(items)
        return true
    }
}