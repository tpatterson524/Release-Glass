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

struct MainContentView: View {
    @Query(
        filter: #Predicate<Release> { $0.isHidden == false },
        sort: \Release.releaseDate,
        order: .reverse
    ) private var allReleases: [Release]

    @Query(filter: #Predicate<Artist> { $0.isFollowing == true }) private var followedArtists: [Artist]

    @State private var sidebarSelection: SidebarDestination = .upcoming
    @State private var typeFilter: ReleaseType?
    @State private var selectedReleaseID: UUID?
    @State private var showingArtistSearch = false
    @State private var inspectedRelease: Release?

    private var filteredReleases: [Release] {
        let followedIDs = Set(followedArtists.map(\.id))

        let bySection = allReleases.filter { release in
            guard let artistID = release.artist?.id, followedIDs.contains(artistID) else {
                return false
            }
            switch sidebarSelection {
            case .upcoming:
                let status = release.status()
                return status == .upcoming || status == .today || status == .tba
            case .newThisWeek:
                return release.isNew
            case .allReleases:
                return true
            case .artists:
                return false
            }
        }

        let byType = typeFilter == nil ? bySection : bySection.filter { $0.type == typeFilter }

        // Sort upcoming releases soonest-first (with TBA at the end); sort past/all releases newest-first.
        if sidebarSelection == .upcoming {
            return byType.sorted { lhs, rhs in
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
            return byType.sorted { lhs, rhs in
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

    private var activePalette: ArtworkPalette {
        if let selectedReleaseID,
           let match = allReleases.first(where: { $0.id == selectedReleaseID }) {
            return match.palette
        }
        return filteredReleases.first?.palette ?? ArtworkPalette.fallback
    }

    var body: some View {
        ZStack {
            AmbientBackdrop(palette: activePalette)

            HStack(alignment: .top, spacing: 16) {
                SidebarView(
                    selection: $sidebarSelection,
                    showingArtistSearch: $showingArtistSearch
                )
                .frame(width: 225)

                VStack(alignment: .leading, spacing: 12) {
                    if sidebarSelection == .artists {
                        ArtistsListView(showingArtistSearch: $showingArtistSearch)
                    } else {
                        if #available(macOS 26, *) {
                            LiveTypeFilterBar(selection: $typeFilter)
                        }

                        if filteredReleases.isEmpty {
                            emptyState
                        } else {
                            ScrollView {
                                LazyVGrid(
                                    columns: [GridItem(.adaptive(minimum: 190), spacing: 18)],
                                    spacing: 18
                                ) {
                                    ForEach(filteredReleases) { release in
                                        ReleaseCardView(
                                            release: release,
                                            isSelected: release.id == selectedReleaseID,
                                            onInspect: { inspectedRelease = release }
                                        )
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
                                        .onTapGesture {
                                            withAnimation(.smooth) {
                                                selectedReleaseID = release.id
                                                if release.isNew {
                                                    release.isNew = false
                                                }
                                            }
                                        }
                                    }
                                }
                                .padding(12)
                            }
                            .scrollIndicators(.hidden)
                        }
                    }
                }
            }
            .padding(16)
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
                Label("Welcome to Release Glass", systemImage: "opticaldisc")
            } description: {
                Text("Follow your favorite artists to track upcoming releases and new drops.")
            } actions: {
                Button("Follow an Artist") {
                    showingArtistSearch = true
                }
                .buttonStyle(.borderedProminent)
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

@available(macOS 26, *)
private struct LiveTypeFilterBar: View {
    @Binding var selection: ReleaseType?

    
    
    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                ForEach([ReleaseType.album, .ep, .single, .live]) { type in
                    Button {
                        withAnimation(.smooth) {
                            selection = (selection == type) ? nil : type
                        }
                    } label: {
                        Label(type.displayName, systemImage: type.symbolName)
                    }
                    .buttonStyle(.glass)
                    .tint(selection == type ? Color.white : nil)
                }
            }
        }
    }
}

extension Notification.Name {
    static let openArtistSearch = Notification.Name("ReleaseGlass.openArtistSearch")
}
