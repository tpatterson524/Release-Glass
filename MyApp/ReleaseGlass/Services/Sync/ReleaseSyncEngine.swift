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

import Foundation

/// Coordinates `ITunesSearchProvider`, `MusicBrainzProvider`, and `ReleaseStore`.
/// Handles cross-provider ID resolution, concurrent discography fetches, and observable sync state for the UI.
@MainActor
@Observable
final class ReleaseSyncEngine {
    private(set) var isSyncing = false
    private(set) var syncingArtistIDs: Set<UUID> = []
    private(set) var lastSyncError: String?
    private(set) var lastSyncedAt: Date?

    private let store: ReleaseStore
    private let itunes: ITunesSearchProvider
    private let contactProvider: @Sendable () -> String

    init(
        store: ReleaseStore,
        itunes: ITunesSearchProvider = ITunesSearchProvider(),
        contactProvider: @escaping @Sendable () -> String = {
            UserDefaults.standard.string(forKey: "musicBrainzContact") ?? ""
        }
    ) {
        self.store = store
        self.itunes = itunes
        self.contactProvider = contactProvider
    }

    private func makeMusicBrainz() -> MusicBrainzProvider? {
        let contact = contactProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !contact.isEmpty else { return nil }
        return MusicBrainzProvider(contact: contact)
    }

    // MARK: Search

    /// Searches iTunes first for fast, accurate artist matches; falls back to MusicBrainz if configured.
    func searchArtists(matching query: String) async throws -> [ProviderArtist] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var results = try await itunes.searchArtists(matching: trimmed)
        if results.isEmpty, let mb = makeMusicBrainz() {
            results = try await mb.searchArtists(matching: trimmed)
        }
        return results
    }

    // MARK: Follow & Sync

    /// Follows a search result, cross-links its iTunes/MusicBrainz IDs, and performs an initial catalog sync.
    @discardableResult
    func followAndSync(_ found: ProviderArtist) async throws -> SyncSummary {
        let ref = try await store.follow(found)
        return try await sync(artist: ref, isInitialSync: true)
    }

    /// Syncs a single followed artist across all linked providers.
    @discardableResult
    func sync(artist ref: ArtistRef, isInitialSync: Bool = false) async throws -> SyncSummary {
        syncingArtistIDs.insert(ref.id)
        defer { syncingArtistIDs.remove(ref.id) }

        var itunesID = ref.itunesID
        var mbID = ref.musicBrainzID
        let mb = makeMusicBrainz()

        // Cross-resolve missing provider IDs so we get both 1000x1000 artwork AND announced future dates.
        if mbID == nil, let mb {
            if let resolved = try? await mb.resolveArtist(named: ref.name) {
                try? await store.link(resolved, toArtist: ref.id)
                mbID = resolved.sourceID
            }
        }
        if itunesID == nil {
            if let matches = try? await itunes.searchArtists(matching: ref.name),
               let exact = matches.first(where: { Release.normalisedKey($0.name) == Release.normalisedKey(ref.name) }) {
                try? await store.link(exact, toArtist: ref.id)
                itunesID = exact.sourceID
            }
        }

        // Fetch from both providers concurrently when both IDs are known.
        async let itunesReleases: [ProviderRelease] = {
            guard let itunesID else { return [] }
            return try await itunes.releases(forArtistWithID: itunesID)
        }()

        async let mbReleases: [ProviderRelease] = {
            guard let mbID, let mb else { return [] }
            return try await mb.releases(forArtistWithID: mbID)
        }()

        // Tolerate one provider failing as long as the other succeeds.
        var combined: [ProviderRelease] = []
        var firstError: Error?

        do {
            combined += try await itunesReleases
        } catch {
            firstError = error
        }

        do {
            combined += try await mbReleases
        } catch {
            if firstError == nil { firstError = error }
        }

        if combined.isEmpty, let firstError {
            lastSyncError = firstError.localizedDescription
            throw firstError
        }

        let summary = try await store.apply(combined, toArtist: ref.id, isInitialSync: isInitialSync)
        lastSyncError = nil
        lastSyncedAt = .now
        return summary
    }

    /// Syncs every followed artist in the library.
    @discardableResult
    func syncAll() async -> SyncSummary {
        guard !isSyncing else { return SyncSummary() }
        isSyncing = true
        defer { isSyncing = false }

        var total = SyncSummary()
        do {
            let artists = try await store.followedArtists()
            for artist in artists {
                if let summary = try? await sync(artist: artist, isInitialSync: false) {
                    total.inserted += summary.inserted
                    total.updated += summary.updated
                    total.datesChanged += summary.datesChanged
                    total.insertedIDs += summary.insertedIDs
                }
            }
            lastSyncedAt = .now
        } catch {
            lastSyncError = error.localizedDescription
        }
        return total
    }
}