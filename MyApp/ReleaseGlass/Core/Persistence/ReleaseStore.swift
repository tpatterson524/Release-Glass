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
    /// Each incoming release is matched to one of the artist's releases by `match(_:artistName:in:)`,
    /// or added as a new one.
    ///
    /// Merge rules: the more precise date wins; iTunes exact dates beat other exact dates; MusicBrainz
    /// types beat iTunes inferred types; iTunes 1000x1000 artwork beats Cover Art Archive fallbacks.
    /// - Parameter isInitialSync: Marks already-released items as seen so a new follow doesn't
    ///   flood the "new" badge with an artist's back catalogue.
    func apply(_ incoming: [ProviderRelease], toArtist artistID: UUID, isInitialSync: Bool = false) throws -> SyncSummary {
        let artist = try requireArtist(artistID)
        var summary = SyncSummary()
        // The artist's releases, loaded once; releases added during this pass join the list as they're made.
        var releases = artist.releases ?? []

        for repaired in Self.unlinkMismatchedCatalogs(in: releases, incoming: incoming) {
            summary.updated += 1
            summary.datesChanged.append(repaired.id)
        }

        for dto in incoming {
            if let release = Self.match(dto, artistName: artist.name, in: releases) {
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
            release.isShortForm = dto.isShortForm
            switch dto.source {
            case .itunes: release.itunesID = dto.sourceID
            case .musicBrainz: release.musicBrainzReleaseGroupID = dto.sourceID
            }
            release.trackCount = dto.trackCount
            release.storeURL = dto.storeURL
            release.isNew = isInitialSync ? release.status() != .released : true

            modelContext.insert(release)
            release.artist = artist // wire the relationship only after insertion
            releases.append(release)

            summary.inserted += 1
            summary.insertedIDs.append(release.id)
            if release.releaseDate != nil { summary.datesChanged.append(release.id) }
        }

        for (kept, removed) in Self.combinableHalves(in: releases) {
            if Self.combine(removed, into: kept) { summary.datesChanged.append(kept.id) }
            summary.updated += 1
            summary.inserted -= summary.insertedIDs.contains(removed.id) ? 1 : 0
            summary.insertedIDs.removeAll { $0 == removed.id }
            summary.datesChanged.removeAll { $0 == removed.id }
            modelContext.delete(removed)
        }

        artist.lastSyncedAt = .now
        try modelContext.save()
        return summary
    }

    /// Which of an artist's releases `dto` is, or nil if it's a new one.
    ///
    /// 1. The release with the same ID from the same catalog: what that catalog sent before.
    /// 2. Otherwise one with the same normalised title (`Release.dedupeKey`) and the same kind: a single
    ///    or EP only matches a single or EP, and an album only matches an album (`Release.kindsMatch`).
    ///    That's what keeps a single apart from the album named after it, while versions a catalog lists
    ///    separately under one title (an album's explicit and clean editions) still merge. Among several,
    ///    one known to be the same kind beats one whose kind is unknown, and one without an ID from this
    ///    catalog yet beats one that has one.
    static func match(_ dto: ProviderRelease, artistName: String, in releases: [Release]) -> Release? {
        if let sameID = releases.first(where: { $0.sourceID(for: dto.source) == dto.sourceID }) {
            return sameID
        }
        let key = Release.makeDedupeKey(artistName: artistName, title: dto.title)
        let candidates = releases.filter {
            $0.dedupeKey == key && Release.kindsMatch($0.kind, dto.kind)
        }
        return candidates.min { a, b in
            rank(a, for: dto) < rank(b, for: dto)
        }
    }

    /// Lower is a better candidate for `dto`. See `match(_:artistName:in:)`.
    private static func rank(_ release: Release, for dto: ProviderRelease) -> Int {
        let sameKind = dto.kind != nil && release.kind == dto.kind
        let free = release.sourceID(for: dto.source) == nil
        return (sameKind ? 0 : 2) + (free ? 0 : 1)
    }

    /// Repairs releases that link one catalog's single or EP to the other catalog's album of the same
    /// name, which versions that matched on title alone could do. When this sync has both linked copies
    /// and they're of opposite kinds, the release drops its MusicBrainz link and takes everything the
    /// catalogs supply (type, date, artwork, store link) from its iTunes copy alone, and its Spotify link is looked up again. It keeps your hidden,
    /// seen and notified state. The MusicBrainz copy is then matched again like any other.
    /// Returns the repaired releases, whose dates may have changed.
    static func unlinkMismatchedCatalogs(in releases: [Release], incoming: [ProviderRelease]) -> [Release] {
        var fromITunes: [String: ProviderRelease] = [:]
        var musicBrainzKind: [String: Bool] = [:]
        for dto in incoming {
            switch dto.source {
            case .itunes: fromITunes[dto.sourceID] = dto
            case .musicBrainz: musicBrainzKind[dto.sourceID] = dto.kind
            }
        }
        var repaired: [Release] = []
        for release in releases {
            guard let itunesID = release.itunesID, let mbID = release.musicBrainzReleaseGroupID,
                  let itunes = fromITunes[itunesID], let itunesKind = itunes.kind,
                  let mbKind = musicBrainzKind[mbID], itunesKind != mbKind
            else { continue }
            release.musicBrainzReleaseGroupID = nil
            release.type = itunes.type
            release.isShortForm = itunes.kind
            release.releaseDate = itunes.releaseDate
            release.datePrecision = itunes.releaseDate == nil ? .unknown : itunes.datePrecision
            if release.artworkURL != itunes.artworkURL {
                release.artworkURL = itunes.artworkURL
                release.paletteCSV = ""
            }
            release.trackCount = itunes.trackCount
            release.storeURL = itunes.storeURL
            // Found through the wrong MusicBrainz link, so it may open the other release; look it up again.
            release.spotifyURL = nil
            release.lastUpdatedAt = .now
            repaired.append(release)
        }
        return repaired
    }

    /// Pairs of releases that are two halves of one: same title, kinds that match, one with only an
    /// iTunes ID and the other with only a MusicBrainz ID. Matching never makes these, but a repair
    /// can leave them, when an earlier sync had only one catalog and gave the other half its own
    /// release. Returns (kept, removed) pairs; the iTunes half is kept.
    static func combinableHalves(in releases: [Release]) -> [(kept: Release, removed: Release)] {
        var pairs: [(kept: Release, removed: Release)] = []
        var used: Set<PersistentIdentifier> = []
        let itunesOnly = releases.filter { $0.itunesID != nil && $0.musicBrainzReleaseGroupID == nil }
        let musicBrainzOnly = releases.filter { $0.itunesID == nil && $0.musicBrainzReleaseGroupID != nil }
        for kept in itunesOnly {
            guard let removed = musicBrainzOnly.first(where: {
                !used.contains($0.persistentModelID)
                    && $0.dedupeKey == kept.dedupeKey
                    && Release.kindsMatch($0.kind, kept.kind)
            }) else { continue }
            used.insert(removed.persistentModelID)
            pairs.append((kept, removed))
        }
        return pairs
    }

    /// Moves `removed`'s MusicBrainz half into `kept`, using the same rules as `merge`, and keeps your
    /// state from both: hidden or seen in either stays hidden or seen. Returns whether the date changed.
    static func combine(_ removed: Release, into kept: Release) -> Bool {
        kept.musicBrainzReleaseGroupID = removed.musicBrainzReleaseGroupID
        if removed.type != .other { kept.type = removed.type }
        if let kind = removed.isShortForm { kept.isShortForm = kind }
        var dateChanged = false
        if let date = removed.releaseDate, removed.datePrecision.rank > kept.datePrecision.rank {
            kept.releaseDate = date
            kept.datePrecision = removed.datePrecision
            dateChanged = true
        }
        if kept.artworkURL == nil, let url = removed.artworkURL {
            kept.artworkURL = url
            kept.paletteCSV = ""
        }
        if kept.trackCount == nil { kept.trackCount = removed.trackCount }
        if kept.storeURL == nil { kept.storeURL = removed.storeURL }
        // The MusicBrainz half's Spotify link came from its release group, so it beats a title search.
        if let url = removed.spotifyURL { kept.spotifyURL = url }
        kept.isHidden = kept.isHidden || removed.isHidden
        kept.isNew = kept.isNew && removed.isNew
        kept.firstSeenAt = min(kept.firstSeenAt, removed.firstSeenAt)
        if let notified = removed.notifiedAt, kept.notifiedAt.map({ $0 < notified }) ?? true {
            kept.notifiedAt = notified
        }
        kept.lastUpdatedAt = .now
        return dateChanged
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

        // Kind (single/EP or full-length): as for type, MusicBrainz is authoritative, and iTunes's
        // (which follows its track count) is used until MusicBrainz has weighed in.
        if let kind = dto.isShortForm, release.isShortForm != kind,
           release.isShortForm == nil || dto.source == .musicBrainz || release.musicBrainzReleaseGroupID == nil {
            release.isShortForm = kind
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