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

enum SidebarDestination: String, CaseIterable, Codable, Hashable, Identifiable {
    case upcoming
    case newThisWeek
    case allReleases
    case artists

    static let orderDefaultsKey = "sidebarDestinationOrder"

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

    /// Reads the saved sidebar order from `UserDefaults` (falling back to `allCases`).
    static func savedOrder(defaults: UserDefaults = .standard) -> [SidebarDestination] {
        let raw = defaults.string(forKey: orderDefaultsKey) ?? ""
        let parsed = raw
            .split(separator: ",")
            .compactMap { SidebarDestination(rawValue: String($0)) }

        var result: [SidebarDestination] = []
        for item in parsed where !result.contains(item) {
            result.append(item)
        }
        for item in allCases where !result.contains(item) {
            result.append(item)
        }
        return result
    }

    /// The top-most destination in the user's customized sidebar order, used as the initial view on launch.
    static var defaultInitial: SidebarDestination {
        savedOrder().first ?? .upcoming
    }

    /// Determines whether a release belongs in this sidebar section using precomputed date bounds.
    /// Upcoming is strictly future releases only; All Releases is present backwards (excluding TBA).
    func includes(_ release: Release, bounds: ReleaseDateBounds) -> Bool {
        let status = release.status(using: bounds)
        guard status != .tba else { return false }

        switch self {
        case .upcoming:
            return status == .upcoming
        case .newThisWeek:
            return release.isNew
        case .allReleases:
            return status == .released || status == .today
        case .artists:
            return false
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

    @AppStorage(SidebarDestination.orderDefaultsKey) private var storedOrderRaw: String = ""
    @State private var orderedDestinations: [SidebarDestination] = SidebarDestination.savedOrder()
    @State private var draggingItem: SidebarDestination?
    @State private var dragTranslationY: CGFloat = 0
    @State private var hoveredItem: SidebarDestination?

    private let rowHeight: CGFloat = 34
    private let rowSpacing: CGFloat = 6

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
            let status = bounds.status(for: release.releaseDate, precision: release.datePrecision)
            guard status != .tba else { continue }

            if release.isNew { new += 1 }
            if status == .upcoming {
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

    private func persistOrder(_ items: [SidebarDestination]) {
        storedOrderRaw = items.map(\.rawValue).joined(separator: ",")
    }

    var body: some View {
        let counts = sectionCounts
        VStack(alignment: .leading, spacing: 8) {
            Button {
                showingArtistSearch = true
            } label: {
                HStack(spacing: 8) {
                    Text("Follow an Artist")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    Spacer()

                    Image(systemName: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Follow an artist (⌘N)")

            Divider()
                .overlay(.white.opacity(0.15))
                .padding(.bottom, 4)

            VStack(alignment: .leading, spacing: rowSpacing) {
                ForEach(orderedDestinations) { item in
                    let isDraggingThis = draggingItem == item

                    navRow(item, count: count(for: item, using: counts))
                        .frame(height: rowHeight)
                        .offset(y: isDraggingThis ? dragTranslationY : 0)
                        .zIndex(isDraggingThis ? 10 : 0)
                        .gesture(reorderGesture(for: item))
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
            orderedDestinations = SidebarDestination.savedOrder()
        }
    }

    private func reorderGesture(for item: SidebarDestination) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if draggingItem == nil {
                    draggingItem = item
                    #if canImport(AppKit)
                    NSCursor.closedHand.push()
                    #endif
                }

                guard draggingItem == item,
                      let currentIndex = orderedDestinations.firstIndex(of: item) else {
                    return
                }

                let step = rowHeight + rowSpacing
                dragTranslationY = value.translation.height

                let indexOffset = Int((dragTranslationY / step).rounded())
                let targetIndex = min(max(currentIndex + indexOffset, 0), orderedDestinations.count - 1)

                if targetIndex != currentIndex {
                    withAnimation(.snappy(duration: 0.22)) {
                        orderedDestinations.move(
                            fromOffsets: IndexSet(integer: currentIndex),
                            toOffset: targetIndex > currentIndex ? targetIndex + 1 : targetIndex
                        )
                    }
                    dragTranslationY -= CGFloat(targetIndex - currentIndex) * step
                    persistOrder(orderedDestinations)
                }
            }
            .onEnded { _ in
                withAnimation(.snappy(duration: 0.2)) {
                    draggingItem = nil
                    dragTranslationY = 0
                }
                persistOrder(orderedDestinations)
                #if canImport(AppKit)
                NSCursor.pop()
                #endif
            }
    }

    private func navRow(_ item: SidebarDestination, count: Int) -> some View {
        let isSelected = selection == item
        let isDraggingThis = draggingItem == item
        let isHoveredOrDragging = hoveredItem == item || isDraggingThis

        return Button {
            guard draggingItem == nil else { return }
            withAnimation(.smooth(duration: 0.2)) {
                selection = item
            }
        } label: {
            HStack(spacing: 8) {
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
                    .fontWeight(isSelected || isDraggingThis ? .semibold : .regular)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 4)

                if count > 0 {
                    Text("\(count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.white.opacity(isSelected ? 0.22 : 0.10), in: Capsule())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.white.opacity(
                        isDraggingThis ? 0.24 : (isSelected ? 0.18 : (hoveredItem == item ? 0.08 : 0.0))
                    ))
                    .overlay {
                        if isDraggingThis {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(.white.opacity(0.32), lineWidth: 0.75)
                        }
                    }
            }
            .scaleEffect(isDraggingThis ? 1.02 : 1.0)
            .shadow(color: .black.opacity(isDraggingThis ? 0.22 : 0), radius: 8, y: 4)
            .animation(.snappy(duration: 0.18), value: isDraggingThis)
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

    /// Custom reorder glyph matching three horizontal bars flanked by up/down triangles.
    private struct ReorderHandleIcon: View {
        var body: some View {
            VStack(spacing: 1.5) {
                VStack(spacing: 2) {
                    Capsule().frame(width: 12, height: 1.5)
                    Capsule().frame(width: 12, height: 1.5)
                    Capsule().frame(width: 12, height: 1.5)
                }
            }
            .foregroundStyle(.secondary)
        }
    }
}
