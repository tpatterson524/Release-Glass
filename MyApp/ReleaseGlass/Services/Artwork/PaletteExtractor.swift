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

import AppKit
import CoreGraphics
import Foundation

/// Downsamples album artwork to a 32x32 bitmap and extracts 4 distinct, vibrant hex colors
/// suitable for driving `AmbientBackdrop`'s mesh gradient.
nonisolated enum PaletteExtractor {
    private static let sampleSize = 32

    /// Downloads (or hits `URLSession.shared`'s cache for) `url` and extracts a 4-color hex palette.
    static func extractPalette(from url: URL, session: URLSession = .shared) async -> ArtworkPalette? {
        do {
            let (data, _) = try await session.data(from: url)
            return extractPalette(from: data)
        } catch {
            return nil
        }
    }

    static func extractPalette(from imageData: Data) -> ArtworkPalette? {
        guard let nsImage = NSImage(data: imageData),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }

        return extractPalette(from: cgImage)
    }

    static func extractPalette(from cgImage: CGImage) -> ArtworkPalette? {
        let width = sampleSize
        let height = sampleSize
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)

        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else { return nil }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Quantize RGB channels into 16 bins per channel (4,096 buckets) to cluster similar colors.
        struct Bucket {
            var count: Int = 0
            var rSum: Int = 0
            var gSum: Int = 0
            var bSum: Int = 0
        }

        var buckets: [Int: Bucket] = [:]

        for i in stride(from: 0, to: pixels.count, by: bytesPerPixel) {
            let a = pixels[i + 3]
            guard a > 128 else { continue }

            let r = Int(pixels[i])
            let g = Int(pixels[i + 1])
            let b = Int(pixels[i + 2])

            let key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4)
            var bucket = buckets[key, default: Bucket()]
            bucket.count += 1
            bucket.rSum += r
            bucket.gSum += g
            bucket.bSum += b
            buckets[key] = bucket
        }

        struct Candidate {
            let r: Double
            let g: Double
            let b: Double
            let score: Double
        }

        let candidates: [Candidate] = buckets.values.map { bucket in
            let r = Double(bucket.rSum) / Double(bucket.count) / 255.0
            let g = Double(bucket.gSum) / Double(bucket.count) / 255.0
            let b = Double(bucket.bSum) / Double(bucket.count) / 255.0

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let saturation = maxC == 0 ? 0 : delta / maxC
            let brightness = maxC

            // Reward vibrant mid-to-bright tones; penalize near-black and blown-out white.
            let brightnessWeight = (brightness < 0.12 || brightness > 0.94) ? 0.25 : 1.0
            let saturationBoost = 1.0 + (saturation * 3.5)
            let score = Double(bucket.count) * saturationBoost * brightnessWeight

            return Candidate(r: r, g: g, b: b, score: score)
        }
        .sorted { $0.score > $1.score }

        guard !candidates.isEmpty else { return nil }

        // Pick up to 4 visually distinct colors (minimum Euclidean RGB distance of 0.22).
        var chosen: [Candidate] = []
        for candidate in candidates {
            let isDistinct = chosen.allSatisfy { existing in
                let dr = candidate.r - existing.r
                let dg = candidate.g - existing.g
                let db = candidate.b - existing.b
                return sqrt(dr * dr + dg * dg + db * db) >= 0.22
            }
            if isDistinct {
                chosen.append(candidate)
                if chosen.count == 4 { break }
            }
        }

        // Pad if artwork is monochrome (e.g., black-and-white live covers like TFTOOL).
        while chosen.count < 4, let next = candidates.dropFirst(chosen.count).first ?? chosen.first {
            chosen.append(next)
        }

        let hexes = chosen.map { c in
            String(
                format: "#%02X%02X%02X",
                Int((c.r * 255).rounded()),
                Int((c.g * 255).rounded()),
                Int((c.b * 255).rounded())
            )
        }
        return ArtworkPalette(hexes: hexes)
    }
}