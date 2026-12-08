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

import Foundation

/// Coordinates `ITunesSearchProvider`, `MusicBrainzProvider`, and `ReleaseStore`.
/// Handles cross-provider ID resolution, concurrent discography fetches, and observable sync state for the UI.
@MainActor
@Observable
final class ReleaseSyncEngine {
    private(set) var isSyncing = false
    private(set) var syncingArtistIDs: Set<UUID> = []
    private(set) var lastSyncError: String?
    /// When any sync last succeeded, shown in the sidebar.
    private(set) var lastSyncedAt: Date?
    /// When a sync of every followed artist last finished. `BackgroundScheduler` skips the launch
    /// sync if this is recent. Both dates are saved, so they survive a relaunch.
    private(set) var lastFullSyncAt: Date?

    private let store: ReleaseStore
    private let itunes: ITunesSearchProvider
    @ObservationIgnored private let photos: ArtistPhotoService
    @ObservationIgnored private let spotifyLinks: SpotifyLinkService
    private let contactProvider: @Sendable () -> String
    @ObservationIgnored private let defaults: UserDefaults

    private enum DefaultsKey {
        static let lastSyncedAt = "lastSyncedAt"
        static let lastFullSyncAt = "lastFullSyncAt"
    }

    init(
        store: ReleaseStore,
        itunes: ITunesSearchProvider = ITunesSearchProvider(),
        defaults: UserDefaults = .standard,
        contactProvider: @escaping @Sendable () -> String = {
            UserDefaults.standard.string(forKey: "musicBrainzContact") ?? ""
        }
    ) {
        self.store = store
        self.itunes = itunes
        self.photos = ArtistPhotoService(store: store)
        self.spotifyLinks = SpotifyLinkService()
        self.defaults = defaults
        self.contactProvider = contactProvider
        self.lastSyncedAt = defaults.object(forKey: DefaultsKey.lastSyncedAt) as? Date
        self.lastFullSyncAt = defaults.object(forKey: DefaultsKey.lastFullSyncAt) as? Date
    }

    /// Records a successful sync of one artist, or (`full`) of the whole library, and saves it.
    private func recordSync(full: Bool) {
        let now = Date.now
        lastSyncedAt = now
        defaults.set(now, forKey: DefaultsKey.lastSyncedAt)
        if full {
            lastFullSyncAt = now
            defaults.set(now, forKey: DefaultsKey.lastFullSyncAt)
        }
    }

    /// Looks up missing artist photos and Spotify album links in the background. Never blocks or fails a sync.
    private func scheduleEnrichmentRefresh() {
        let container = store.modelContainer
        Task { [photos, spotifyLinks] in
            await photos.refreshMissingPhotos()
            await spotifyLinks.refreshMissingLinks(in: container)
        }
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

    /// Follows a search result, cross-links its iTunes/MusicBrainz IDs when unambiguous, and performs an initial catalog sync.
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
        let targetNameKey = Release.normalisedKey(ref.name)

        // Cross-resolve missing provider IDs ONLY when the target provider has a single
        // unambiguous exact-name match. This prevents common artist names (e.g. "Henrik")
        // from merging distinct artists' discographies onto one profile.
        if mbID == nil, let mb, !targetNameKey.isEmpty {
            if let matches = try? await mb.searchArtists(matching: ref.name) {
                let exactMatches = matches.filter { Release.normalisedKey($0.name) == targetNameKey }
                if exactMatches.count == 1, let unique = exactMatches.first {
                    try? await store.link(unique, toArtist: ref.id)
                    mbID = unique.sourceID
                }
            }
        }

        if itunesID == nil, !targetNameKey.isEmpty {
            if let matches = try? await itunes.searchArtists(matching: ref.name) {
                let exactMatches = matches.filter { Release.normalisedKey($0.name) == targetNameKey }
                if exactMatches.count == 1, let unique = exactMatches.first {
                    try? await store.link(unique, toArtist: ref.id)
                    itunesID = unique.sourceID
                }
            }
        }

        // Fetch from both providers concurrently when both IDs are known.
        let resolvedITunesID = itunesID
        async let itunesReleases: [ProviderRelease] = {
            guard let resolvedITunesID else { return [] }
            return try await itunes.releases(forArtistWithID: resolvedITunesID)
        }()

        let resolvedMBID = mbID
        async let mbReleases: [ProviderRelease] = {
            guard let resolvedMBID, let mb else { return [] }
            return try await mb.releases(forArtistWithID: resolvedMBID)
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
        recordSync(full: false)
        // During syncAll() the enrichment pass runs once at the end instead of after every artist.
        if !isSyncing { scheduleEnrichmentRefresh() }
        return summary
    }

    /// Syncs every followed artist in the library in randomized order.
    @discardableResult
    func syncAll() async -> SyncSummary {
        guard !isSyncing else { return SyncSummary() }
        isSyncing = true
        defer { isSyncing = false }

        var total = SyncSummary()
        do {
            let artists = try await store.followedArtists().shuffled()
            var anySucceeded = false
            for artist in artists {
                if let summary = try? await sync(artist: artist, isInitialSync: false) {
                    anySucceeded = true
                    total.inserted += summary.inserted
                    total.updated += summary.updated
                    total.datesChanged += summary.datesChanged
                    total.insertedIDs += summary.insertedIDs
                }
            }
            // Count it as a full sync unless every artist failed (offline, say), so the next
            // launch tries again instead of waiting for the next scheduled sync.
            if anySucceeded || artists.isEmpty {
                recordSync(full: true)
            }
        } catch {
            lastSyncError = error.localizedDescription
        }
        scheduleEnrichmentRefresh()
        return total
    }
}