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
import SwiftUI

/// Loads images without writing them to disk: an ephemeral URLSession with no URLCache, plus a small
/// in-memory cache for the current session. Deezer's developer FAQ says images may not be stored,
/// so artist photos go through this loader instead of `AsyncImage` (which uses the shared disk cache).
@MainActor
final class EphemeralImageLoader {
    static let shared = EphemeralImageLoader()

    private let session: URLSession
    private let memory = NSCache<NSURL, NSImage>()
    private var inFlight: [URL: Task<Data?, Never>] = [:]

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
        memory.countLimit = 200
        memory.totalCostLimit = 64 * 1024 * 1024 // about 64 MB of decoded pixels
    }

    func image(for url: URL) async -> NSImage? {
        if let cached = memory.object(forKey: url as NSURL) { return cached }
        guard let data = await loadData(url), let image = NSImage(data: data) else { return nil }
        let cost = Int(image.size.width * image.size.height * 4)
        memory.setObject(image, forKey: url as NSURL, cost: cost)
        return image
    }

    private func loadData(_ url: URL) async -> Data? {
        if let existing = inFlight[url] { return await existing.value }
        let task = Task<Data?, Never> { [session] in
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return data
        }
        inFlight[url] = task
        let data = await task.value
        inFlight[url] = nil
        return data
    }
}

/// A circular artist avatar: Deezer photo, then the newest album cover, then a symbol.
/// If the photo fails to load (bad URL, offline), the next option is used automatically.
struct ArtistAvatar: View {
    var photoURL: URL?
    var fallbackArtworkURL: URL?
    var size: CGFloat = 44
    var tint: Color = .white

    @State private var image: NSImage?

    /// Deezer sizes: 250 for small avatars, 500 for medium, 1000 for hero use.
    private var deezerSide: Int { size <= 100 ? 250 : (size <= 250 ? 500 : 1000) }

    /// Apple's artwork CDN serves one cover at many sizes via the "1000x1000bb" token in its URL.
    /// An avatar doesn't need 1000 px, and smaller images keep memory low across a long artist list.
    private func smallerCover(_ url: URL) -> URL {
        guard url.host?.hasSuffix("mzstatic.com") == true else { return url }
        let side = deezerSide == 250 ? 200 : deezerSide
        return URL(string: url.absoluteString.replacingOccurrences(of: "1000x1000bb", with: "\(side)x\(side)bb")) ?? url
    }

    var body: some View {
        ZStack {
            Circle().fill(.ultraThinMaterial)

            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                Image(systemName: "music.mic")
                    .font(.system(size: size * 0.4, weight: .light))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            Circle().strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(0.30), tint.opacity(0.1), Color.white.opacity(0.1)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
        }
        .shadow(color: tint.opacity(0.07), radius: size * 0.1, y: size * 0.08)
        .task(id: [photoURL, fallbackArtworkURL]) {
            image = nil
            let candidates = [photoURL?.deezerSized(deezerSide), fallbackArtworkURL.map(smallerCover)].compactMap { $0 }
            for url in candidates {
                if let loaded = await EphemeralImageLoader.shared.image(for: url) {
                    withAnimation(.easeOut(duration: 0.25)) { image = loaded }
                    return
                }
            }
        }
    }
}
