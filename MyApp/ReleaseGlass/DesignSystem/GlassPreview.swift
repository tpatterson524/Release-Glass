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

import SwiftUI

// Sample data only. Artists and titles are invented placeholders.
private struct SampleRelease: Identifiable {
    let id = UUID()
    let title: String
    let artist: String
    let type: ReleaseType
    let date: String
    let palette: ArtworkPalette
}

private let sampleReleases: [SampleRelease] = [
    .init(title: "Afterglow Static", artist: "Neon Tides", type: .album, date: "12 Dec 2026",
          palette: ArtworkPalette(hexes: ["#FF5E7E", "#7B2FF7", "#1B1F5E", "#FFB36B"])),
    .init(title: "Low Orbit", artist: "Marguerite Vale", type: .ep, date: "Today",
          palette: ArtworkPalette(hexes: ["#2EC4B6", "#0B3C5D", "#9AE3D0", "#1D2D44"])),
    .init(title: "Paper Lanterns", artist: "The Quiet Harbor", type: .single, date: "9 Jan 2027",
          palette: ArtworkPalette(hexes: ["#F4A259", "#BC4B51", "#5B8E7D", "#8CB369"])),
    .init(title: "Glasshouse", artist: "Ode to Ruth", type: .album, date: "February 2027",
          palette: ArtworkPalette(hexes: ["#A0C4FF", "#BDB2FF", "#FFC6FF", "#4361EE"])),
    .init(title: "Midnight Ledger", artist: "Kaito Brandt", type: .live, date: "28 Nov 2026",
          palette: ArtworkPalette(hexes: ["#E63946", "#1D3557", "#457B9D", "#F1FAEE"])),
    .init(title: "Salt & Signal", artist: "Dune Chorus", type: .single, date: "TBA",
          palette: ArtworkPalette(hexes: ["#E9C46A", "#264653", "#2A9D8F", "#F4A261"]))
]

private struct ReleaseGlassCard: View {
    let release: SampleRelease
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            artwork

            VStack(alignment: .leading, spacing: 2) {
                Text(release.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(release.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack {
                Text(release.type.displayName)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.white.opacity(0.18), in: Capsule())
                Spacer()
                Text(release.date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .liquidGlassCard(tint: release.palette.colors.first ?? .white)
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: LiquidGlassTokens.cardRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.9), lineWidth: 2)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: LiquidGlassTokens.cardRadius, style: .continuous))
    }

    private var artwork: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(
                LinearGradient(
                    colors: release.palette.colors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                Image(systemName: release.type.symbolName)
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(.white.opacity(0.55))
            }
    }
}

/// Floating filter chips. Real Liquid Glass: the buttons share one `GlassEffectContainer`,
/// so neighbouring glass shapes render together and can morph into each other.
@available(macOS 26, *)
private struct TypeFilterBar: View {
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

struct GlassPreviewScene: View {
    @State private var selectedID: SampleRelease.ID?
    @State private var typeFilter: ReleaseType?

    private var visibleReleases: [SampleRelease] {
        guard let typeFilter else { return sampleReleases }
        return sampleReleases.filter { $0.type == typeFilter }
    }

    private var activePalette: ArtworkPalette {
        sampleReleases.first { $0.id == selectedID }?.palette ?? sampleReleases[0].palette
    }

    var body: some View {
        ZStack {
            AmbientBackdrop(palette: activePalette)

            HStack(alignment: .top, spacing: 16) {
                sidebar
                    .frame(width: 220)

                VStack(alignment: .leading, spacing: 12) {
                    if #available(macOS 26, *) {
                        TypeFilterBar(selection: $typeFilter)
                    }

                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 18)], spacing: 18) {
                            ForEach(visibleReleases) { release in
                                ReleaseGlassCard(release: release, isSelected: release.id == selectedID)
                                    .onTapGesture {
                                        withAnimation(.smooth) { selectedID = release.id }
                                    }
                            }
                        }
                        .padding(12)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .padding(16)
        }
        .frame(minWidth: 960, minHeight: 640)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Releases")
                .font(.title3.weight(.semibold))
                .padding(.bottom, 8)

            Label("Upcoming", systemImage: "calendar")
            Label("New this week", systemImage: "sparkles")
            Label("Artists", systemImage: "person.2")
            Label("Notifications", systemImage: "bell")
        }
        .labelStyle(.titleAndIcon)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassPlate(cornerRadius: 28)
    }
}

#Preview("Liquid Glass direction") {
    GlassPreviewScene()
}
