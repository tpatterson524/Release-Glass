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

struct MainContentView: View {
    @Query(
        filter: #Predicate<Release> { $0.isHidden == false },
        sort: \Release.releaseDate,
        order: .reverse
    ) private var allReleases: [Release]

    @Query(filter: #Predicate<Artist> { $0.isFollowing == true }) private var followedArtists: [Artist]

    @State private var sidebarSelection: SidebarDestination = SidebarDestination.defaultInitial
    @State private var typeFilter: ReleaseType?
    @State private var searchText = ""
    @State private var dateFilter = ReleaseDateFilter()
    @State private var selectedReleaseID: UUID?
    @State private var showingArtistSearch = false
    @State private var inspectedRelease: Release?

    private var hasActiveSearchOrDateFilter: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || dateFilter.isActive
    }

    private var hasAnyActiveFilter: Bool {
        hasActiveSearchOrDateFilter || typeFilter != nil
    }

    private var sectionReleases: [Release] {
        let followedIDs = Set(followedArtists.map(\.id))
        let bounds = ReleaseDateBounds()

        return allReleases.filter { release in
            guard let artistID = release.artist?.id, followedIDs.contains(artistID) else {
                return false
            }
            guard release.status(using: bounds) != .tba else {
                return false
            }
            return sidebarSelection.includes(release, bounds: bounds)
        }
    }

    private func sortedFilteredReleases(from baseSection: [Release]) -> [Release] {
        let byType = typeFilter == nil ? baseSection : baseSection.filter { $0.type == typeFilter }

        let bySearch = hasActiveSearchOrDateFilter
            ? byType.filter { $0.matches(searchQuery: searchText, dateFilter: dateFilter) }
            : byType

        // Sort upcoming releases soonest-first; sort past/all releases newest-first.
        if sidebarSelection == .upcoming {
            return bySearch.sorted { lhs, rhs in
                switch (lhs.releaseDate, rhs.releaseDate) {
                case let (l?, r?):
                    if l != r { return l < r }
                    return lhs.type.sortPriority < rhs.type.sortPriority
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return lhs.title < rhs.title
                }
            }
        } else {
            return bySearch.sorted { lhs, rhs in
                switch (lhs.releaseDate, rhs.releaseDate) {
                case let (l?, r?):
                    if l != r { return l > r }
                    return lhs.type.sortPriority < rhs.type.sortPriority
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return lhs.title < rhs.title
                }
            }
        }
    }

    private func activePalette(for visibleReleases: [Release]) -> ArtworkPalette {
        if let selectedReleaseID,
           let match = allReleases.first(where: { $0.id == selectedReleaseID }) {
            return match.palette
        }
        return visibleReleases.first?.palette ?? ArtworkPalette.fallback
    }

    var body: some View {
        let baseReleases = sidebarSelection == .artists ? [] : sectionReleases
        let visibleReleases = sidebarSelection == .artists ? [] : sortedFilteredReleases(from: baseReleases)

        ZStack {
            AmbientBackdrop(palette: activePalette(for: visibleReleases))
                .ignoresSafeArea()

            VStack(spacing: 12) {
                // Top window bar aligned with traffic lights on the left and the album grid's leading edge on the right
                HStack(spacing: 16) {
                    Spacer()
                        .frame(width: 225)

                    if sidebarSelection != .artists {
                        HStack(spacing: 12) {
                            LiveTypeFilterBar(selection: $typeFilter)
                                .fixedSize(horizontal: true, vertical: false)

                            Spacer(minLength: 8)

                            if hasAnyActiveFilter {
                                Text("\(visibleReleases.count.formatted()) of \(baseReleases.count.formatted()) releases")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .contentTransition(.numericText())
                            }

                            LiquidGlassSearchBar(
                                text: $searchText,
                                prompt: "Search artist, release, or date…",
                                dateFilter: $dateFilter
                            )
                        }
                        .padding(.leading, 14)
                    } else {
                        Spacer()
                    }
                }
                .frame(height: 36)
                .padding(.top, 10)
                .padding(.horizontal, 16)
                .background(WindowDragArea())

                HStack(alignment: .top, spacing: 16) {
                    SidebarView(
                        selection: $sidebarSelection,
                        showingArtistSearch: $showingArtistSearch
                    )
                    .frame(width: 225)

                    Group {
                        if sidebarSelection == .artists {
                            ArtistsListView(showingArtistSearch: $showingArtistSearch)
                        } else if visibleReleases.isEmpty {
                            emptyState
                        } else {
                            ReleaseGridWithTimeline(
                                releases: visibleReleases,
                                selectedReleaseID: $selectedReleaseID,
                                inspectedRelease: $inspectedRelease
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .ignoresSafeArea(.container, edges: .top)
        }
        .frame(minWidth: 960, minHeight: 640)
        .sheet(isPresented: $showingArtistSearch) {
            ArtistSearchSheet()
        }
        .onReceive(NotificationCenter.default.publisher(for: .openArtistSearch)) { _ in
            showingArtistSearch = true
        }
        .sheet(item: $inspectedRelease) { release in
            ReleaseDetailSheet(release: release)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if followedArtists.isEmpty {
            ContentUnavailableView {
                Label("Welcome to Release Glass", systemImage: "record.circle")
            } description: {
                Text("Follow your favorite artists to track upcoming releases and new drops.")
            } actions: {
                Button("Follow an Artist") {
                    showingArtistSearch = true
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if hasActiveSearchOrDateFilter {
            ContentUnavailableView {
                Label("No Matching Releases", systemImage: "magnifyingglass")
            } description: {
                Text("No releases match your current search or date filter.")
            } actions: {
                Button("Clear Search & Filters") {
                    withAnimation(.smooth) {
                        searchText = ""
                        dateFilter = ReleaseDateFilter()
                    }
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView(
                "No Releases Here",
                systemImage: "music.note.list",
                description: Text(
                    sidebarSelection == .upcoming
                    ? "None of your followed artists have announced upcoming releases yet. Try switching to All Releases."
                    : "No releases match the active filter."
                )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Release Grid + Dynamic Timeline Scrubber

private struct ReleaseGridWithTimeline: View {
    let releases: [Release]
    @Binding var selectedReleaseID: UUID?
    @Binding var inspectedRelease: Release?

    @State private var model = TimelineScrubberModel(milestones: [], totalItems: 0)

    private var timelineCacheKey: String {
        "\(releases.count)|\(releases.first?.id.uuidString ?? "")|\(releases.last?.id.uuidString ?? "")"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .trailing) {
                gridScrollView(model: model)

                if model.isVisible {
                    DynamicTimelineScrubber(
                        model: model,
                        totalCount: releases.count,
                        onScrubToRelease: { targetID, animated in
                            if animated {
                                withAnimation(.snappy(duration: 0.25)) {
                                    proxy.scrollTo(targetID, anchor: .top)
                                }
                            } else {
                                proxy.scrollTo(targetID, anchor: .top)
                            }
                        }
                    )
                    .padding(.vertical, 10)
                    .padding(.trailing, 2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            if model.totalItems != releases.count {
                model = TimelineScrubberModel.build(from: releases)
            }
        }
        .onChange(of: timelineCacheKey) { _, _ in
            model = TimelineScrubberModel.build(from: releases)
        }
    }

    @ViewBuilder
    private func gridScrollView(model: TimelineScrubberModel) -> some View {
        let dateBounds = ReleaseDateBounds()

        let baseScroll = ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 190), spacing: 18)],
                spacing: 18
            ) {
                ForEach(releases) { release in
                    ReleaseCardView(
                        release: release,
                        isSelected: release.id == selectedReleaseID,
                        dateBounds: dateBounds,
                        onInspect: { inspectedRelease = release }
                    )
                    .id(release.id)
                    .onTapGesture(count: 2) {
                        inspectedRelease = release
                    }
                    .onTapGesture(count: 1) {
                        withAnimation(.smooth) {
                            selectedReleaseID = release.id
                            if release.isNew {
                                release.isNew = false
                            }
                        }
                    }
                }
            }
            .padding(.top, 14)
            .padding(.bottom, 28)
            .padding(.leading, 14)
            .padding(.trailing, model.isVisible ? 64 : 14)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scrollContentBackground(.hidden)
        .scrollIndicators(model.isVisible ? .never : .automatic)
        .background(TransparentScrollViewHelper())
        .mask {
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [.clear, .black],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 14)

                HStack(spacing: 0) {
                    LinearGradient(
                        colors: [.clear, .black],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 12)

                    Color.black
                }

                LinearGradient(
                    colors: [.black, .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 24)
            }
        }

        if #available(macOS 26, *) {
            baseScroll
                .scrollEdgeEffectStyle(.none, for: .all)
        } else {
            baseScroll
        }
    }
}

#if canImport(AppKit)
/// Clears AppKit's underlying `NSScrollView` / `NSClipView` background drawing on macOS
/// so no dark rectangular backing layer appears over `AmbientBackdrop`.
private struct TransparentScrollViewHelper: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            var current: NSView? = view
            while let candidate = current {
                if let scrollView = candidate as? NSScrollView {
                    scrollView.drawsBackground = false
                    scrollView.contentView.drawsBackground = false
                    break
                }
                current = candidate.superview
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Allows dragging the macOS window from empty spaces in the unified custom top header bar.
/// Allows dragging the macOS window from empty spaces in the unified custom top header bar
/// and aligns the traffic lights with the sidebar's leading edge (`x = 16`) and the top bar's
/// horizontal centerline (`y = 28` from the top of the window).
private struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = DraggableTitlebarView()
        DispatchQueue.main.async {
            view.configureAndPositionTrafficLights()
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            (nsView as? DraggableTitlebarView)?.configureAndPositionTrafficLights()
        }
    }

    private final class DraggableTitlebarView: NSView {
        private var resizeObserver: NSObjectProtocol?

        override var mouseDownCanMoveWindow: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configureAndPositionTrafficLights()

            if let resizeObserver {
                NotificationCenter.default.removeObserver(resizeObserver)
                self.resizeObserver = nil
            }
            if let window {
                resizeObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.didResizeNotification,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    self?.configureAndPositionTrafficLights()
                }
            }
        }

        deinit {
            if let resizeObserver {
                NotificationCenter.default.removeObserver(resizeObserver)
            }
        }

        func configureAndPositionTrafficLights() {
            guard let window else { return }
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)

            let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
            let standardButtons = buttons.compactMap { window.standardWindowButton($0) }
            guard let firstButton = standardButtons.first,
                  let container = firstButton.superview else {
                return
            }

            // Sidebar leading edge = 16pt from window left; top bar centerline = 28pt from window top.
            let targetLeadingX: CGFloat = 16
            let targetCenterYFromWindowTop: CGFloat = 28
            let buttonSpacing: CGFloat = 20 // standard macOS 12pt button + 8pt gap

            // Convert target window coordinates into the titlebar container's coordinate space.
            let containerTopInWindow = container.convert(
                NSPoint(x: 0, y: container.isFlipped ? 0 : container.bounds.height),
                to: nil
            ).y
            let distanceFromContainerTop = window.frame.height - containerTopInWindow
            let localCenterYFromTop = targetCenterYFromWindowTop - distanceFromContainerTop

            for (index, button) in standardButtons.enumerated() {
                let size = button.frame.size
                let x = targetLeadingX + CGFloat(index) * buttonSpacing
                let y: CGFloat = container.isFlipped
                    ? (localCenterYFromTop - size.height / 2)
                    : (container.bounds.height - localCenterYFromTop - size.height / 2)

                button.setFrameOrigin(NSPoint(x: x, y: y))
            }
        }
    }
}
#endif

private struct TimelineMilestone: Identifiable {
    let id: String
    let label: String
    let shortLabel: String
    let targetReleaseID: UUID
    /// Normalized position (0.0 at top ... 1.0 at bottom) based on index in the visible grid.
    let fraction: CGFloat
    let itemCount: Int
}

private struct TimelineScrubberModel {
    let milestones: [TimelineMilestone]
    let totalItems: Int

    var isVisible: Bool {
        totalItems >= 12 && milestones.count >= 2
    }

    static func build(from releases: [Release]) -> TimelineScrubberModel {
        guard releases.count >= 12 else {
            return TimelineScrubberModel(milestones: [], totalItems: releases.count)
        }

        let dated = releases.compactMap(\.releaseDate)
        let cal = Calendar.current

        enum Granularity {
            case year
            case monthYear
            case monthDay
        }

        let granularity: Granularity
        if let minDate = dated.min(), let maxDate = dated.max() {
            let days = abs(cal.dateComponents([.day], from: minDate, to: maxDate).day ?? 0)
            if days > 540 {
                granularity = .year
            } else if days > 45 {
                granularity = .monthYear
            } else {
                granularity = .monthDay
            }
        } else {
            granularity = .year
        }

        let monthYearFormatter = DateFormatter()
        monthYearFormatter.dateFormat = "MMM yyyy"

        let shortMonthFormatter = DateFormatter()
        shortMonthFormatter.dateFormat = "MMM ''yy"

        let monthDayFormatter = DateFormatter()
        monthDayFormatter.dateFormat = "MMM d"

        struct RawBucket {
            let key: String
            let label: String
            let shortLabel: String
            let firstIndex: Int
            let firstReleaseID: UUID
            var count: Int
        }

        var orderedKeys: [String] = []
        var buckets: [String: RawBucket] = [:]

        for (index, release) in releases.enumerated() {
            let key: String
            let label: String
            let shortLabel: String

            if let date = release.releaseDate {
                switch granularity {
                case .year:
                    let year = cal.component(.year, from: date)
                    key = "y-\(year)"
                    label = String(year)
                    shortLabel = String(year)
                case .monthYear:
                    let comps = cal.dateComponents([.year, .month], from: date)
                    key = "ym-\(comps.year ?? 0)-\(comps.month ?? 0)"
                    label = monthYearFormatter.string(from: date)
                    shortLabel = shortMonthFormatter.string(from: date)
                case .monthDay:
                    let comps = cal.dateComponents([.year, .month, .day], from: date)
                    key = "ymd-\(comps.year ?? 0)-\(comps.month ?? 0)-\(comps.day ?? 0)"
                    label = monthDayFormatter.string(from: date)
                    shortLabel = monthDayFormatter.string(from: date)
                }
            } else {
                key = "tba"
                label = "Date TBA"
                shortLabel = "TBA"
            }

            if var existing = buckets[key] {
                existing.count += 1
                buckets[key] = existing
            } else {
                orderedKeys.append(key)
                buckets[key] = RawBucket(
                    key: key,
                    label: label,
                    shortLabel: shortLabel,
                    firstIndex: index,
                    firstReleaseID: release.id,
                    count: 1
                )
            }
        }

        let denom = max(CGFloat(releases.count - 1), 1)
        let milestones: [TimelineMilestone] = orderedKeys.compactMap { key in
            guard let b = buckets[key] else { return nil }
            let fraction = min(max(CGFloat(b.firstIndex) / denom, 0), 1)
            return TimelineMilestone(
                id: b.key,
                label: b.label,
                shortLabel: b.shortLabel,
                targetReleaseID: b.firstReleaseID,
                fraction: fraction,
                itemCount: b.count
            )
        }

        return TimelineScrubberModel(milestones: milestones, totalItems: releases.count)
    }
}

private struct DynamicTimelineScrubber: View {
    let model: TimelineScrubberModel
    let totalCount: Int
    let onScrubToRelease: (UUID, Bool) -> Void

    @State private var isHovering = false
    @State private var isDragging = false
    @State private var pointerFraction: CGFloat = 0
    @State private var activeMilestone: TimelineMilestone?
    @State private var lastScrubbedReleaseID: UUID?

    private var isInteracting: Bool {
        isHovering || isDragging
    }

    /// Filters displayed labels so dense timelines never overlap vertically.
    private func visibleLabelMilestones(in height: CGFloat) -> [TimelineMilestone] {
        guard height > 40 else { return [] }
        let minSpacing: CGFloat = 24
        var kept: [TimelineMilestone] = []
        var lastY: CGFloat = -.infinity

        for (idx, milestone) in model.milestones.enumerated() {
            let y = milestone.fraction * height
            let isFirst = idx == 0
            let isLast = idx == model.milestones.count - 1

            if isFirst {
                kept.append(milestone)
                lastY = y
            } else if isLast {
                if y - lastY < minSpacing, kept.count > 1 {
                    kept.removeLast()
                }
                kept.append(milestone)
            } else if y - lastY >= minSpacing {
                kept.append(milestone)
                lastY = y
            }
        }
        return kept
    }

    private func nearestMilestone(to fraction: CGFloat) -> TimelineMilestone? {
        model.milestones.min { abs($0.fraction - fraction) < abs($1.fraction - fraction) }
    }

    var body: some View {
        GeometryReader { geo in
            let height = max(geo.size.height, 1)
            let labeledMilestones = visibleLabelMilestones(in: height)

            ZStack(alignment: .trailing) {
                // Subtle ambient rail line
                Capsule()
                    .fill(.white.opacity(isInteracting ? 0.22 : 0.10))
                    .frame(width: 2)
                    .padding(.trailing, 42)

                // Intermediate minor tick marks along the rail
                let tickCount = min(max(Int(height / 8), 12), 72)
                ForEach(0..<tickCount, id: \.self) { idx in
                    let t = CGFloat(idx) / CGFloat(max(tickCount - 1, 1))
                    Capsule()
                        .fill(.white.opacity(isInteracting ? 0.24 : 0.12))
                        .frame(width: 4, height: 1)
                        .position(x: geo.size.width - 43, y: t * height)
                }

                // Major milestone ticks + year/month labels
                ForEach(labeledMilestones) { milestone in
                    let y = milestone.fraction * height
                    let isHighlighted = activeMilestone?.id == milestone.id && isInteracting

                    HStack(spacing: 5) {
                        Capsule()
                            .fill(isHighlighted ? Color.cyan : .white.opacity(0.45))
                            .frame(width: isHighlighted ? 10 : 7, height: isHighlighted ? 2 : 1.5)

                        Text(milestone.shortLabel)
                            .font(.system(size: 10, weight: isHighlighted ? .bold : .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(isHighlighted ? .primary : .secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .frame(width: 46, alignment: .leading)
                    .position(x: geo.size.width - 23, y: y)
                }

                // Floating Liquid Glass scrub bubble + thumb indicator while hovering or dragging
                if isInteracting, let current = activeMilestone ?? nearestMilestone(to: pointerFraction) {
                    let y = min(max(pointerFraction * height, 14), height - 14)

                    HStack(spacing: 8) {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(current.label)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.primary)
                            Text("\(current.itemCount) \(current.itemCount == 1 ? "release" : "releases")")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .modifier(LiquidGlassCapsuleModifier())
                        .shadow(color: .black.opacity(0.25), radius: 8, y: 3)

                        Capsule()
                            .fill(Color.cyan)
                            .frame(width: 4, height: 22)
                            .shadow(color: .cyan.opacity(0.5), radius: 4)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .position(x: geo.size.width - 82, y: y)
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    isHovering = true
                    let f = min(max(location.y / height, 0), 1)
                    pointerFraction = f
                    activeMilestone = nearestMilestone(to: f)
                case .ended:
                    isHovering = false
                    if !isDragging {
                        activeMilestone = nil
                    }
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        let f = min(max(value.location.y / height, 0), 1)
                        pointerFraction = f
                        if let target = nearestMilestone(to: f) {
                            activeMilestone = target
                            if lastScrubbedReleaseID != target.targetReleaseID {
                                lastScrubbedReleaseID = target.targetReleaseID
                                onScrubToRelease(target.targetReleaseID, value.translation == .zero)
                            }
                        }
                    }
                    .onEnded { _ in
                        isDragging = false
                        lastScrubbedReleaseID = nil
                        if !isHovering {
                            activeMilestone = nil
                        }
                    }
            )
        }
        .frame(width: 52)
    }
}

/// Unified Liquid Glass segmented capsule for filtering releases by type.
private struct LiveTypeFilterBar: View {
    @Binding var selection: ReleaseType?
    @Namespace private var tabNamespace

    private enum FilterTab: Hashable, Identifiable {
        case all
        case typed(ReleaseType)

        var id: Self { self }

        var title: String {
            switch self {
            case .all: "All"
            case .typed(let type): type.displayName
            }
        }

        var symbolName: String {
            switch self {
            case .all: "square.grid.2x2"
            case .typed(.album): "record.circle"
            case .typed(let type): type.symbolName
            }
        }

        var releaseType: ReleaseType? {
            switch self {
            case .all: nil
            case .typed(let type): type
            }
        }
    }

    private var tabs: [FilterTab] {
        [.all, .typed(.album), .typed(.ep), .typed(.single), .typed(.live)]
    }

    private var activeTab: FilterTab {
        if let selection {
            return .typed(selection)
        }
        return .all
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs) { tab in
                let isSelected = activeTab == tab

                Button {
                    withAnimation(.snappy(duration: 0.28, extraBounce: 0.08)) {
                        if tab != .all && selection == tab.releaseType {
                            selection = nil
                        } else {
                            selection = tab.releaseType
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.symbolName)
                            .font(.caption.weight(.semibold))
                        Text(tab.title)
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(.white.opacity(0.18))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(.white.opacity(0.28), lineWidth: 0.75)
                                )
                                .matchedGeometryEffect(id: "activeFilterTab", in: tabNamespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(3)
        .modifier(LiquidGlassCapsuleModifier())
    }
}

/// Reusable Liquid Glass search capsule with optional exact-date / date-range filter popover.
struct LiquidGlassSearchBar: View {
    @Binding var text: String
    var prompt: String
    var dateFilter: Binding<ReleaseDateFilter>? = nil

    @FocusState private var isFocused: Bool
    @State private var showingDatePopover = false

    private var isDateFilterActive: Bool {
        dateFilter?.wrappedValue.isActive == true
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.subheadline)

            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .onExitCommand {
                    if !text.isEmpty {
                        withAnimation(.smooth) { text = "" }
                    } else {
                        isFocused = false
                    }
                }

            if !text.isEmpty {
                Button {
                    withAnimation(.smooth) {
                        text = ""
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
            }

            if let dateFilter {
                            Capsule()
                                .fill(.white.opacity(0.2))
                                .frame(width: 1, height: 14)

                            Button {
                                showingDatePopover.toggle()
                            } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isDateFilterActive ? "calendar.badge.checkmark" : "calendar")
                            .foregroundStyle(isDateFilterActive ? .cyan : .secondary)

                        if isDateFilterActive {
                            Text(dateFilter.wrappedValue.mode == .onDate ? "Date" : "Range")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.cyan)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help(dateFilter.wrappedValue.summaryLabel)
                .popover(isPresented: $showingDatePopover, arrowEdge: .bottom) {
                    DateFilterPopover(filter: dateFilter)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(minWidth: 200, maxWidth: 300)
        .modifier(LiquidGlassCapsuleModifier())
        .background {
            Button("") {
                isFocused = true
            }
            .keyboardShortcut("f", modifiers: .command)
            .opacity(0)
            .allowsHitTesting(false)
        }
    }
}

private struct DateFilterPopover: View {
    @Binding var filter: ReleaseDateFilter

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center) {
                Label("Release Date", systemImage: "calendar")
                    .font(.headline)

                Spacer()

                if filter.isActive {
                    Button("Reset") {
                        withAnimation(.smooth) {
                            filter.mode = .any
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            Picker("Mode", selection: $filter.mode.animation(.smooth)) {
                ForEach(ReleaseDateFilterMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Divider()
                .overlay(.primary.opacity(0.12))

            switch filter.mode {
            case .any:
                VStack(alignment: .leading, spacing: 6) {
                    Text("Showing all release dates")
                        .font(.subheadline.weight(.medium))

                    Text("Choose On Date or Date Range above, or type a year range like \"2025-2026\" directly in the search bar.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)

            case .onDate:
                HStack {
                    Text("Date")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Spacer()

                    DatePicker(
                        "Release Date",
                        selection: $filter.exactDate,
                        displayedComponents: .date
                    )
                    .labelsHidden()
                }
                .padding(.vertical, 4)

            case .dateRange:
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 12) {
                        HStack {
                            Text("From")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                            Spacer()

                            DatePicker(
                                "From",
                                selection: $filter.startDate,
                                displayedComponents: .date
                            )
                            .labelsHidden()
                        }

                        HStack {
                            Text("To")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                            Spacer()

                            DatePicker(
                                "To",
                                selection: $filter.endDate,
                                displayedComponents: .date
                            )
                            .labelsHidden()
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Quick Presets")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            presetButton("This Month") {
                                let cal = Calendar.current
                                let start = cal.date(from: cal.dateComponents([.year, .month], from: .now)) ?? .now
                                let end = cal.date(byAdding: DateComponents(month: 1, day: -1), to: start) ?? .now
                                filter.startDate = start
                                filter.endDate = end
                            }

                            presetButton("Last 30 Days") {
                                filter.startDate = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
                                filter.endDate = .now
                            }

                            presetButton("This Year") {
                                let cal = Calendar.current
                                let year = cal.component(.year, from: .now)
                                filter.startDate = cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? .now
                                filter.endDate = cal.date(from: DateComponents(year: year, month: 12, day: 31)) ?? .now
                            }
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 340)
    }

    private func presetButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.smooth) {
                action()
            }
        } label: {
            Text(title)
                .font(.caption)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}

private struct LiquidGlassCapsuleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.75))
        }
    }
}

extension Notification.Name {
    static let openArtistSearch = Notification.Name("ReleaseGlass.openArtistSearch")
}
