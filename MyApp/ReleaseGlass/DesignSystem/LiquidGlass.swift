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
import SwiftUI

// Named `LiquidGlassTokens` (not `Glass`) to avoid colliding with SwiftUI's `Glass` type in macOS 26.
enum LiquidGlassTokens {
    static let cardRadius: CGFloat = 26
    static let plateRadius: CGFloat = 22
    static let hoverScale: CGFloat = 1.02
    static let hoverSpring = Animation.spring(duration: 0.4, bounce: 0.28)
}

/// A hand-built glass card: material, artwork tint, inner shadow, a specular rim,
/// and a highlight that follows the pointer.
///
/// Use it for *content* cards. For controls, toolbars and sidebars, prefer `glassPlate`,
/// which uses the system's real Liquid Glass on macOS 26.
struct LiquidGlassCard: ViewModifier {
    var cornerRadius: CGFloat
    var tint: Color
    var isInteractive: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoverPoint: CGPoint?

    
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }
    private var isHovering: Bool { hoverPoint != nil }

    func body(content: Content) -> some View {
        content
            .background { glassBody }
            .overlay { rim }
            .overlay { specular }
            .clipShape(shape)
            // Two shadows: a coloured ambient glow plus a tight contact shadow.
            .shadow(color: tint.opacity(0.28), radius: 28, y: 14)
            .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
            .scaleEffect(isHovering && isInteractive && !reduceMotion ? LiquidGlassTokens.hoverScale : 1)
            .animation(LiquidGlassTokens.hoverSpring, value: isHovering)
            .onContinuousHover { phase in
                guard isInteractive else { return }
                switch phase {
                case .active(let point): hoverPoint = point
                case .ended: hoverPoint = nil
                }
            }
    }

    // MARK: Layers

    @ViewBuilder
    private var glassBody: some View {
        if reduceTransparency {
            // Accessibility fallback: opaque surface, same tint.
            shape.fill(Color(nsColor: .windowBackgroundColor))
                .overlay { shape.fill(tint.opacity(0.14)) }
        } else {
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(
                    LinearGradient(
                        colors: [tint.opacity(0.30), tint.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                innerShadow
            }
        }
    }

    /// A blurred dark stroke, offset down and clipped to the shape: reads as depth along the lower edges.
    private var innerShadow: some View {
        shape
            .stroke(Color.black.opacity(0.18), lineWidth: 8)
            .blur(radius: 6)
            .offset(y: 4)
            .clipShape(shape)
    }

    /// The specular rim: bright at the top-left where light hits, fading through the tint, catching again at the bottom-right.
    private var rim: some View {
        shape.strokeBorder(
            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(0.70), location: 0.0),
                    .init(color: Color.white.opacity(0.08), location: 0.35),
                    .init(color: tint.opacity(0.22), location: 0.65),
                    .init(color: Color.white.opacity(0.38), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            lineWidth: 1
        )
    }

    /// A soft glare under the pointer.
    private var specular: some View {
        GeometryReader { proxy in
            if let point = hoverPoint, isInteractive {
                RadialGradient(
                    colors: [Color.white.opacity(0.30), Color.white.opacity(0)],
                    center: UnitPoint(
                        x: point.x / max(proxy.size.width, 1),
                        y: point.y / max(proxy.size.height, 1)
                    ),
                    startRadius: 0,
                    endRadius: 160
                )
                .blendMode(.plusLighter)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: isHovering)
        .allowsHitTesting(false)
    }
}

extension View {
    /// Hand-built glass card for content surfaces. `tint` is usually the artwork's dominant colour.
    func liquidGlassCard(
        tint: Color = .white,
        cornerRadius: CGFloat = LiquidGlassTokens.cardRadius,
        interactive: Bool = true
    ) -> some View {
        modifier(LiquidGlassCard(cornerRadius: cornerRadius, tint: tint, isInteractive: interactive))
    }

    /// Real system Liquid Glass on macOS 26+, with the hand-built card as a fallback on older systems.
    /// Intended for the functional layer: sidebars, toolbars, floating controls, badges.
    @ViewBuilder
    func glassPlate(
        tint: Color? = nil,
        cornerRadius: CGFloat = LiquidGlassTokens.plateRadius
    ) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular.tint(tint?.opacity(0.35)), in: .rect(cornerRadius: cornerRadius))
        } else {
            liquidGlassCard(tint: tint ?? .white, cornerRadius: cornerRadius, interactive: false)
        }
    }
}
