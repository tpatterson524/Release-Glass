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

/// A small set of colours sampled from album artwork, stored as hex strings so it stays
/// `Sendable` and can be cached on `Release.paletteCSV`. (Sampling itself comes later:
/// downsample to ~32x32 and cluster, or use MusicKit's artwork colours when available.)
nonisolated struct ArtworkPalette: Equatable, Sendable {
    var hexes: [String]

    static let fallback = ArtworkPalette(hexes: ["#3B4BA8", "#7A3FA0", "#1F7A8C", "#C2527A"])

    init(hexes: [String]) {
        self.hexes = hexes.isEmpty ? Self.fallback.hexes : hexes
    }

    init(csv: String) {
        self.init(hexes: csv.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) })
    }

    @MainActor var colors: [Color] { hexes.map { Color(hex: $0) } }
}

extension Release {
    var palette: ArtworkPalette { ArtworkPalette(csv: paletteCSV) }
}

extension Color {
    /// "#RRGGBB" (the leading # is optional). Falls back to gray on malformed input.
    init(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        var value: UInt64 = 0
        guard text.count == 6, Scanner(string: text).scanHexInt64(&value) else {
            self = .gray
            return
        }
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
}

/// A slowly drifting mesh gradient driven by the selected release's palette.
/// Crossfades when the palette changes; freezes when Reduce Motion is on.
struct AmbientBackdrop: View {
    var palette: ArtworkPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let colors = palette.colors

        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : Float(context.date.timeIntervalSinceReferenceDate)
            MeshGradient(
                width: 3,
                height: 3,
                points: Self.points(at: t),
                colors: (0..<9).map { colors[$0 % colors.count] }
            )
        }
        // Darken slightly so text on glass keeps its contrast over saturated colours.
        .overlay(Color.black.opacity(0.28))
        .animation(.smooth(duration: 1.0), value: palette)
        .ignoresSafeArea()
    }

    /// Only the centre and bottom-middle control points drift; edges stay pinned so the mesh never shows gaps.
    private static func points(at t: Float) -> [SIMD2<Float>] {
        let dx = sin(t * 0.35) * 0.10
        let dy = cos(t * 0.27) * 0.10
        let ex = sin(t * 0.21 + 1) * 0.05
        return [
            SIMD2<Float>(0, 0), SIMD2<Float>(0.5, 0), SIMD2<Float>(1, 0),
            SIMD2<Float>(0, 0.5), SIMD2<Float>(0.5 + dx, 0.5 + dy), SIMD2<Float>(1, 0.5),
            SIMD2<Float>(0, 1), SIMD2<Float>(0.5 + ex, 1), SIMD2<Float>(1, 1)
        ]
    }
}
