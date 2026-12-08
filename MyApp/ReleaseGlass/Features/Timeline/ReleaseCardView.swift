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

import AppKit
import ImageIO
import SwiftUI

struct ReleaseCardView: View {
    let release: Release
    let isSelected: Bool
    var dateBounds: ReleaseDateBounds = ReleaseDateBounds()
    var onInspect: (() -> Void)? = nil

    var body: some View {
        let status = release.status(using: dateBounds)
        let isToday = status == .today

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

                Text(isToday ? "Today" : release.releaseDateLabel)
                    .font(.caption)
                    .foregroundStyle(isToday ? .primary : .secondary)
                    .fontWeight(isToday ? .semibold : .regular)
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
                    CachedArtworkThumbnail(url: url, fallbackSymbol: release.type.symbolName)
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

// MARK: - Downsampled Retina Artwork Cache

private actor ArtworkThumbnailLoader {
    static let shared = ArtworkThumbnailLoader()

    private let cache: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 600
        return c
    }()

    private var inFlight: [URL: Task<NSImage?, Never>] = [:]

    func cachedImage(for url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    func loadThumbnail(from url: URL, maxPixelSize: Int = 420) async -> NSImage? {
        if let hit = cache.object(forKey: url as NSURL) {
            return hit
        }
        if let existing = inFlight[url] {
            return await existing.value
        }

        let task = Task<NSImage?, Never> {
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard !Task.isCancelled else { return nil }
                return Self.downsample(data: data, maxPixelSize: maxPixelSize)
            } catch {
                return nil
            }
        }

        inFlight[url] = task
        let result = await task.value
        inFlight[url] = nil

        if let result {
            cache.setObject(result, forKey: url as NSURL)
        }
        return result
    }

    private nonisolated static func downsample(data: Data, maxPixelSize: Int) -> NSImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}

private struct CachedArtworkThumbnail: View {
    let url: URL
    let fallbackSymbol: String

    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .task(id: url) {
            if let cached = await ArtworkThumbnailLoader.shared.cachedImage(for: url) {
                image = cached
                return
            }
            image = await ArtworkThumbnailLoader.shared.loadThumbnail(from: url)
        }
    }
}