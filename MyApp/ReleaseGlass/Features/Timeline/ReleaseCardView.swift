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

import SwiftUI

struct ReleaseCardView: View {
    let release: Release
    let isSelected: Bool

    var onInspect: (() -> Void)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            artwork

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(release.title)
                        .font(.headline)
                        .lineLimit(1)
                    if release.isNew {
                        Circle()
                            .fill(.cyan)
                            .frame(width: 7, height: 7)
                    }
                }
                Text(release.artist?.name ?? "Unknown Artist")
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

                Text(statusOrDateLabel)
                    .font(.caption)
                    .foregroundStyle(release.status() == .today ? .primary : .secondary)
                    .fontWeight(release.status() == .today ? .semibold : .regular)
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
        .contextMenu {
            if let onInspect {
                Button {
                    onInspect()
                } label: {
                    Label("Show Details", systemImage: "info.circle")
                }
                Divider()
            }
            if let storeURL = release.storeURL {
                Link(destination: storeURL) {
                    Label("Open in Apple Music / Web", systemImage: "arrow.up.right.square")
                }
            }
            Button {
                release.isNew.toggle()
            } label: {
                Label(release.isNew ? "Mark as Seen" : "Mark as New", systemImage: "sparkles")
            }
            Divider()
            Button(role: .destructive) {
                release.isHidden = true
            } label: {
                Label("Hide Release", systemImage: "eye.slash")
            }
        }
        .task(id: release.artworkURL) {
            guard release.paletteCSV.isEmpty, let url = release.artworkURL else { return }
            if let extracted = await PaletteExtractor.extractPalette(from: url) {
                release.paletteCSV = extracted.hexes.joined(separator: ",")
            }
       }
    }
    

    private var statusOrDateLabel: String {
        release.status() == .today ? "Today" : release.releaseDateLabel
    }

    private var artwork: some View {
        // Keep the 1:1 rounded square as the layout base so non-square covers (e.g. 16:9 live singles)
        // center-crop cleanly inside the overlay instead of expanding the ZStack and breaking the grid.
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
                if let url = release.artworkURL {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                        default:
                            placeholderSymbol
                        }
                    }
                } else {
                    placeholderSymbol
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var placeholderSymbol: some View {
        Image(systemName: release.type.symbolName)
            .font(.system(size: 44, weight: .light))
            .foregroundStyle(.white.opacity(0.55))
    }
}
