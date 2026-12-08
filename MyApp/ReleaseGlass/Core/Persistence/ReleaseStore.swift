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
import SwiftData

/// Lightweight, `Sendable` snapshot of a followed artist, safe to hand to the sync engine.
struct ArtistRef: Sendable, Hashable, Identifiable {
    let id: UUID
    let name: String
    let itunesID: String?
    let musicBrainzID: String?
}

nonisolated struct SyncSummary: Sendable, Equatable {
    var inserted = 0
    var updated = 0
    /// Releases that gained or changed a date; the notification scheduler should (re)schedule these.
    var datesChanged: [UUID] = []
    /// Releases inserted by this sync.
    var insertedIDs: [UUID] = []
}

enum StoreError: LocalizedError {
    case artistNotFound

    var errorDescription: String? { "That artist is no longer in your library." }
}

/// All background reads and writes. A `@ModelActor` owns its own `ModelContext`, so the UI's
/// main-thread context is never blocked by a sync. Only value types cross its boundary.
@ModelActor
actor ReleaseStore {

    // MARK: Artists

    func followedArtists() throws -> [ArtistRef] {
        let descriptor = FetchDescriptor<Artist>(
            predicate: #Predicate { $0.isFollowing == true },
            sortBy: [SortDescriptor(\.sortName)]
        )
        return try modelContext.fetch(descriptor).map {
            ArtistRef(id: $0.id, name: $0.name, itunesID: $0.itunesID, musicBrainzID: $0.musicBrainzID)
        }
    }

    /// Follows an artist found via a provider search, reusing an existing record when one matches
    /// the exact provider source ID.
    @discardableResult
    func follow(_ found: ProviderArtist) throws -> ArtistRef {
        let artist: Artist
        if let existing = try existingArtist(matching: found) {
            if !existing.isFollowing {
                existing.followedAt = .now
            }
            existing.isFollowing = true
            artist = existing
        } else {
            artist = Artist(
                name: found.name,
                sortName: found.sortName,
                itunesID: found.source == .itunes ? found.sourceID : nil,
                musicBrainzID: found.source == .musicBrainz ? found.sourceID : nil,
                imageURL: found.imageURL
            )
            modelContext.insert(artist)
        }
        try modelContext.save()
        return ArtistRef(id: artist.id, name: artist.name, itunesID: artist.itunesID, musicBrainzID: artist.musicBrainzID)
    }

    /// Records the other provider's ID for an artist, e.g. after unambiguous cross-provider resolution.
    func link(_ found: ProviderArtist, toArtist artistID: UUID) throws {
        let artist = try requireArtist(artistID)
        switch found.source {
        case .itunes:
            artist.itunesID = artist.itunesID ?? found.sourceID
        case .musicBrainz:
            artist.musicBrainzID = artist.musicBrainzID ?? found.sourceID
        }
        if artist.imageURL == nil { artist.imageURL = found.imageURL }
        try modelContext.save()
    }

    /// Unfollows an artist and clears its cached releases so a subsequent re-follow
    /// starts cleanly without stale or cross-merged catalog items.
    func unfollow(artistID: UUID) throws {
        let artist = try requireArtist(artistID)
        artist.isFollowing = false
        artist.lastSyncedAt = nil
        if let cachedReleases = artist.releases {
            for release in cachedReleases {
                modelContext.delete(release)
            }
        }
        try modelContext.save()
    }

    // MARK: Releases

    /// Merges provider results into the library scoped strictly to `artistID`.
    ///
    /// Merge rules: the more precise date wins; iTunes exact dates beat other exact dates; MusicBrainz
    /// types beat iTunes inferred types; iTunes 1000x1000 artwork beats Cover Art Archive fallbacks.
    /// - Parameter isInitialSync: Marks already-released items as seen so a new follow doesn't
    ///   flood the "new" badge with an artist's back catalogue.
    func apply(_ incoming: [ProviderRelease], toArtist artistID: UUID, isInitialSync: Bool = false) throws -> SyncSummary {
        let artist = try requireArtist(artistID)
        var summary = SyncSummary()
        var insertedThisPass: [String: Release] = [:]

        for dto in incoming {
            let key = Release.makeDedupeKey(artistName: artist.name, title: dto.title)

            if let release = try insertedThisPass[key] ?? existingRelease(withKey: key, forArtistID: artist.id) {
                let outcome = merge(dto, into: release)
                if outcome.changed { summary.updated += 1 }
                if outcome.dateChanged { summary.datesChanged.append(release.id) }
                continue
            }

            let release = Release(
                title: dto.title,
                artistName: artist.name,
                type: dto.type,
                releaseDate: dto.releaseDate,
                datePrecision: dto.datePrecision,
                artworkURL: dto.artworkURL
            )
            switch dto.source {
            case .itunes: release.itunesID = dto.sourceID
            case .musicBrainz: release.musicBrainzReleaseGroupID = dto.sourceID
            }
            release.trackCount = dto.trackCount
            release.storeURL = dto.storeURL
            release.isNew = isInitialSync ? release.status() != .released : true

            modelContext.insert(release)
            release.artist = artist // wire the relationship only after insertion
            insertedThisPass[key] = release

            summary.inserted += 1
            summary.insertedIDs.append(release.id)
            if release.releaseDate != nil { summary.datesChanged.append(release.id) }
        }

        artist.lastSyncedAt = .now
        try modelContext.save()
        return summary
    }

    // MARK: Private

    private func existingArtist(matching found: ProviderArtist) throws -> Artist? {
        let sourceID: String? = found.sourceID
        var descriptor: FetchDescriptor<Artist>
        switch found.source {
        case .itunes:
            descriptor = FetchDescriptor(predicate: #Predicate { $0.itunesID == sourceID })
        case .musicBrainz:
            descriptor = FetchDescriptor(predicate: #Predicate { $0.musicBrainzID == sourceID })
        }
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func requireArtist(_ id: UUID) throws -> Artist {
        var descriptor = FetchDescriptor<Artist>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let artist = try modelContext.fetch(descriptor).first else { throw StoreError.artistNotFound }
        return artist
    }

    /// Looks up an existing release matching `key` that belongs strictly to `artistID`,
    /// preventing distinct artists who share a name from sharing or stealing releases.
    private func existingRelease(withKey key: String, forArtistID artistID: UUID) throws -> Release? {
        let targetArtistID: UUID? = artistID
        var descriptor = FetchDescriptor<Release>(
            predicate: #Predicate { $0.dedupeKey == key && $0.artist?.id == targetArtistID }
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func merge(_ dto: ProviderRelease, into release: Release) -> (changed: Bool, dateChanged: Bool) {
        var changed = false
        var dateChanged = false
        let hadITunes = release.itunesID != nil

        switch dto.source {
        case .itunes:
            if release.itunesID == nil { release.itunesID = dto.sourceID; changed = true }
        case .musicBrainz:
            if release.musicBrainzReleaseGroupID == nil { release.musicBrainzReleaseGroupID = dto.sourceID; changed = true }
        }

        // Artwork: fill gaps; iTunes 1000x1000 art replaces non-iTunes art once. A new URL invalidates the cached palette.
        if let url = dto.artworkURL, release.artworkURL != url,
           release.artworkURL == nil || (dto.source == .itunes && !hadITunes) {
            release.artworkURL = url
            release.paletteCSV = ""
            changed = true
        }

        // Type: MusicBrainz is authoritative; iTunes inferred type is used when MusicBrainz hasn't weighed in.
        if dto.source == .musicBrainz, dto.type != .other, release.type != dto.type {
            release.type = dto.type
            changed = true
        } else if dto.source == .itunes, release.musicBrainzReleaseGroupID == nil, release.type != dto.type {
            release.type = dto.type
            changed = true
        }

        // Date: more precise wins; for equal precision iTunes is authoritative.
        if let newDate = dto.releaseDate {
            let moreExact = dto.datePrecision.rank > release.datePrecision.rank
            let itunesMoved = dto.datePrecision.rank == release.datePrecision.rank
                && dto.source == .itunes && release.releaseDate != newDate
            if moreExact || itunesMoved {
                release.releaseDate = newDate
                release.datePrecision = dto.datePrecision
                changed = true
                dateChanged = true
            }
        }

        if release.trackCount == nil, let count = dto.trackCount { release.trackCount = count; changed = true }
        if release.storeURL == nil, let url = dto.storeURL { release.storeURL = url; changed = true }

        if changed { release.lastUpdatedAt = .now }
        return (changed, dateChanged)
    }
}