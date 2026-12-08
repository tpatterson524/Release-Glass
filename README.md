<p align="center">
  <img src="MyApp/Release%20Glass.icon/Assets/Image.png" alt="Release Glass app icon" width="160">
</p>

<h1 align="center">Release Glass</h1>

<p align="center">
  <strong>A native macOS music discography and upcoming-release tracker built with SwiftUI, SwiftData, and Liquid Glass.</strong><br>
  Zero-auth iTunes + MusicBrainz metadata · dynamic artwork color palettes · release-day notifications
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-macOS%2026%2B-black">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI%20%2B%20SwiftData-orange">
  <img alt="Design" src="https://img.shields.io/badge/design-Liquid%20Glass-8a7cff">
  <img alt="API keys" src="https://img.shields.io/badge/API%20keys-none-brightgreen">
  <img alt="License" src="https://img.shields.io/badge/license-GPL--3.0--only-blue">
</p>

<p align="center">
  <img src="docs/screenshots/main-grid.png" alt="Release Glass main discography grid with Liquid Glass sidebar, filter bar, and dynamic timeline scrubber" width="900">
</p>

---

## What it is

Release Glass keeps track of the artists you follow. Follow an artist and the app pulls their
discography (albums, EPs, singles, live records, soundtracks, and more), watches for **announced
future releases**, and sends a local notification on the morning a record comes out.

| Feature Area | How it works under the hood |
|---|---|
| **Native macOS** | Pure SwiftUI for macOS 26+, using AppKit only for `ImageIO` thumbnail downsampling, window titlebar integration, and launching hidden at login. Sandboxed with outgoing network only and standard menu commands (`⌘N` to follow an artist, `⌘F` to search, `⌘,` for Settings). |
| **Discography & upcoming tracker** | Merges each followed artist's back catalogue with announced future dates into one unified timeline across **All Releases**, **New**, **Upcoming**, and **Artists** views. |
| **SwiftUI + SwiftData** | Local `@Model` store for `Artist` and `Release`, written by a background `@ModelActor` (`ReleaseStore`) so multi-provider catalog syncs never block 120fps scrolling. |
| **Liquid Glass** | System `glassEffect` for floating sidebars, segmented filter pills, and search capsules, paired with Metal-cached translucent cards tinted by each cover's artwork. |
| **Zero-auth metadata** | Combines Apple's iTunes Search API and MusicBrainz with no accounts, logins, or API keys required. |
| **Dynamic color palettes** | Samples every cover down to four distinct colors that tint its card and smoothly animate the window's 3×3 `MeshGradient` backdrop when your selection changes. |
| **Release-day notifications** | Local alerts scheduled for **9:00 AM on release day**, automatically reconciled after every sync. |

---

## Screenshots

<table>
  <tr>
    <td width="50%">
      <img src="docs/screenshots/release-detail.png" alt="Release Detail sheet showing extracted artwork palette, catalog source IDs, and Spotify / Apple Music actions">
      <p align="center"><em>Release Detail sheet with extracted color palette, catalog source IDs, and direct Spotify / Apple Music links</em></p>
    </td>
    <td width="50%">
      <img src="docs/screenshots/artists-view.png" alt="Followed Artists view showing per-artist release counts, sync timestamps, and Deezer artist avatars">
      <p align="center"><em>Followed Artists view with per-artist catalog counts, last-sync status, and quick refresh/unfollow controls</em></p>
    </td>
  </tr>
</table>

---

## Features

### 🎵 Follow artists without name collisions
- Search artists directly inside the app (`⌘N` or **Follow an Artist +** in the sidebar). Searches debounce for **350 ms** after you stop typing to stay safely under Apple's rate limit.
- Distinct artists who share the exact same name are disambiguated by genre and provider ID so separate catalogs never merge onto one profile.
- On the initial sync when following an artist, back-catalogue releases that are already out are marked as seen so following an artist with 100+ releases won't flood your **New** view.

### 📅 Fast navigation across 12,000+ releases
- **Customizable Sidebar:** Drag and drop **All Releases**, **New**, **Upcoming**, and **Artists** into your preferred order—the top item automatically becomes your default launch view.
- **Type & Date Filtering:** Filter any view by **All**, **Album**, **EP**, **Single**, or **Live**, search by artist/title, type year ranges (`2024-2026`), or pick an exact date / date range from the search bar's calendar popover.
- **Dynamic Timeline Scrubber:** When browsing 12 or more releases, an interactive timeline rail along the right edge automatically adapts its granularity (**Year**, **Month & Year**, or **Month & Day**) based on the catalog's date span and displays a floating Liquid Glass scrub bubble as you hover or drag.
- **True Date Precision:** MusicBrainz often knows only *"2027"* or *"September 2026"* for early announcements; Release Glass preserves that exact precision instead of inventing *"1 Sep 2026"*.

### 🔍 Release detail & streaming links
Double-click any card (or choose **Show Details** from its context menu) to inspect:
- High-resolution cover art over a backdrop tinted with that release's own extracted palette
- Type and status badges (*Out Today*, *Upcoming*, *Date TBA*, *Released*)
- Release date alongside its precision (*Exact day*, *Month*, *Year*)
- Track count, linked catalog IDs (**iTunes** and **MusicBrainz**), and last-updated timestamp
- Direct **Open in Spotify** (opening natively in `Spotify.app` when installed or falling back to web), **Open in Apple Music**, **Mark as New / Seen**, **Hide**, and **Unfollow** actions

### 🎨 Dynamic artwork color palettes
`PaletteExtractor` samples each cover once and caches the result on the model (`Release.paletteCSV`):
1. Shrinks the artwork to a **32×32** bitmap and groups pixels into 4,096 RGB buckets.
2. Scores buckets by frequency with a bonus for **saturation** and a penalty for near-black and blown-out white.
3. Selects up to **four visually distinct colors** (minimum RGB distance `0.22`), generating balanced palettes even for monochrome covers.
4. Tints each card and smoothly transitions the window's **`AmbientBackdrop`** (`3×3 MeshGradient`) whenever you click a release.

### 🔔 Release-day notifications & background sync
- `NotificationScheduler` schedules local `UNUserNotificationCenter` alerts for **9:00 AM local time** on exact-day release dates for followed artists with notifications enabled.
- Syncs automatically on launch (if more than an hour has elapsed since the last sync) and roughly **every 4 hours** while running, even when the main window is closed.
- **Open at login** (`Settings ▸ Background`) starts Release Glass hidden in the background, accessible anytime from its **menu bar icon** or Dock icon.
- If one catalog is unreachable, the sync completes cleanly using results from the other.

### ♿ Accessibility
- **Reduce Motion** disables the drifting mesh backdrop and card hover scaling.
- **Reduce Transparency** replaces translucent glass surfaces with solid, high-contrast tinted plates.

---

## Zero-auth metadata: how the catalogs work together

Release Glass combines **two free, public catalogs** without requiring accounts, OAuth, or API keys:

| | **Apple iTunes Search API** | **MusicBrainz** |
|---|---|---|
| **Setup** | None—works out of the box. | Optional: add a contact email or URL in **Settings** (`⌘,`) for the `User-Agent` header. |
| **Strengths** | Complete discographies, **exact** release & pre-order dates, **1000×1000** artwork, Apple Music links | Canonical MBIDs, **accurate release types** (*Live*, *Compilation*, *Soundtrack*), early date announcements, and Spotify URL relationships |
| **Artwork** | `100x100bb` thumbnail URLs upgraded to `1000x1000bb` and downsampled to `420px` Retina thumbnails via `ImageIO` | Cover Art Archive (`front-500`) fallback |
| **Rate limiting** | Spaced **3.1 s** apart (~20 req/min) with automatic backoff on `403`/`429` | Spaced **1.1 s** apart (~1 req/sec) with automatic backoff on `503` |

When the same release arrives from both catalogs, `ReleaseStore` deduplicates it **strictly within that artist's catalog** using a normalized `artist|title` key (stripping accents, punctuation, and `" - Single"` / `" - EP"` suffixes):

| Field | Merge rule |
|---|---|
| **Release date** | Higher precision wins (`day > month > year`). At equal precision, **iTunes** wins. |
| **Release type** | **MusicBrainz** wins when available; otherwise inferred from iTunes metadata and track count. |
| **Artwork** | **iTunes** `1000×1000` artwork upgrades Cover Art Archive art and resets the cached palette. |
| **Track count / links** | First catalog to supply a value wins; Spotify links resolve in the background. |

---

## Architecture

```mermaid
flowchart LR
    subgraph UI["SwiftUI (MainActor)"]
        MCV[MainContentView] --> SB[SidebarView]
        MCV --> RC[ReleaseCardView]
        MCV --> TS[DynamicTimelineScrubber]
        MCV --> AL[ArtistsListView]
        MCV --> AS[ArtistSearchSheet]
        MCV --> RD[ReleaseDetailSheet]
        MCV --> BD[AmbientBackdrop]
    end

    subgraph Services
        BS[BackgroundScheduler<br/>launch + every ~4 h] --> SE[ReleaseSyncEngine]
        BS --> NS[NotificationScheduler<br/>9 AM release-day alerts]
        SE --> IT[ITunesSearchProvider]
        SE --> MB[MusicBrainzProvider]
        SE --> SL[SpotifyLinkService]
        SE --> AP[ArtistPhotoService]
        RC --> PE[PaletteExtractor]
    end

    subgraph Persistence
        RS[(ReleaseStore<br/>@ModelActor)] --> SD[(SwiftData<br/>ReleaseGlass.store)]
    end

    SE -->|ProviderRelease DTOs| RS
    UI -->|@Query| SD
    NS --> SD


- **Value types between layers.** Providers return plain `Sendable` structs (`ProviderArtist`, `ProviderRelease`) and never touch SwiftData models. The store hands back `ArtistRef` snapshots in the same way.
- **One actor owns all background writes.** `ReleaseStore` is a `@ModelActor` with its own `ModelContext`. The UI reads the same store through `@Query` on the main context.
- **Provider protocol.** `ReleaseProvider` (`searchArtists`, `releases(forArtistWithID:)`) makes it straightforward to add another catalog.
- **Shared request throttles.** Each catalog has one `RequestThrottle` actor shared by every caller, so the whole app stays within that service's rate limit.
- **Local-only, CloudKit-ready.** The store explicitly disables CloudKit and App Groups, so the app builds with a **free Personal Team**. The models still follow CloudKit's rules (default values, optional relationships, no `.unique`), so iCloud sync can be turned on later.
- **Safe date handling.** `PartialDate` parses `YYYY`, `YYYY-MM`, `YYYY-MM-DD`, and full ISO timestamps, and stores each date at **local noon** so it never shifts a day across time zones or daylight-saving changes.

### Project layout

```
MyApp/
├── ReleaseGlass/
│   ├── App/
│   │   ├── ReleaseGlassApp.swift        # @main, window, menu commands, Settings scene
│   │   ├── AppEnvironment.swift         # Builds and wires the store, sync engine, schedulers, and updater
│   │   ├── AppUpdater.swift             # Sparkle: daily update checks, Check for Updates…
│   │   └── LoginItem.swift              # Open at login (SMAppService); starts hidden when it does
│   ├── Core/
│   │   ├── Models/                      # Artist, Release (+ DatePrecision, ReleaseStatus), ReleaseType
│   │   └── Persistence/                 # Local SwiftData container, ReleaseStore (@ModelActor, merge logic)
│   ├── DesignSystem/
│   │   ├── LiquidGlass.swift            # liquidGlassCard (custom) + glassPlate (system Liquid Glass)
│   │   ├── AmbientBackdrop.swift        # ArtworkPalette + animated MeshGradient backdrop
│   │   └── GlassPreview.swift           # Xcode preview of the design using sample data
│   ├── Features/
│   │   ├── ArtistSearch/                # Search and follow sheet
│   │   ├── MenuBar/                     # Menu bar icon's menu: last sync, Sync Now, Open, Quit
│   │   ├── ReleaseDetail/               # Release detail sheet
│   │   ├── Settings/                    # Open at login, menu bar icon, catalogs, MusicBrainz contact
│   │   ├── Sidebar/                     # Navigation, counts, Sync Now
│   │   └── Timeline/                    # Main grid, release cards, followed-artists list
│   └── Services/
│       ├── Artwork/PaletteExtractor.swift
│       ├── Notifications/NotificationScheduler.swift
│       ├── Providers/                   # ReleaseProvider protocol, iTunes, MusicBrainz, PartialDate
│       └── Sync/                        # ReleaseSyncEngine, BackgroundScheduler
├── Assets.xcassets/                     # App icon set
├── Release Glass.icon/                  # Icon Composer source
└── LICENSE-Sparkle                      # Sparkle's license, shipped inside the app
Config/
├── Info.plist                           # Sparkle keys (feed, public EdDSA key, signed-feed rules)
└── ReleaseGlass.entitlements            # Sandbox access to Sparkle's installer service
scripts/                                 # release.sh and its helpers (see RELEASING.md)
release-notes/                           # One Markdown file per version, shown in the update window
VERSION                                  # The version the next release will have
Release Glass.xcodeproj/
```

---

## Install

1. Download `Release-Glass-<version>.zip` from the
   [latest release](https://github.com/tpatterson524/Release-Glass/releases/latest), unzip it and drag
   `Release Glass.app` to Applications.
2. Open it. The app is notarized, so it opens like any other download.

Updates take care of themselves: the app checks GitHub once a day and offers each new release
with its notes. **Release Glass ▸ Check for Updates…** checks now. Each update, and the list of
updates it comes in, is signed, and the app takes nothing that isn't.

You need macOS 26 (Tahoe) or later.

---

## Building from source

A copy you build yourself doesn't update itself: **Check for Updates…** stays greyed out. Only
published releases look for updates (see [RELEASING.md](RELEASING.md)). To update a copy built
from source, `git pull` and build again.

### Requirements
- **macOS 26** or later (Liquid Glass and `MeshGradient`)
- **Xcode 27** or later. The project uses the newer `project.xcproj` format and was last upgraded with Xcode 27.2.
- An Apple ID for signing. A free **Personal Team** works because the app needs no iCloud or App Group entitlements.

### Build and run
```bash
git clone https://github.com/tpatterson524/Release-Glass.git
cd Release-Glass
open "Release Glass.xcodeproj"
```
1. Select the **Release Glass** target, open **Signing & Capabilities**, and choose your own team. The project is set to its author's team.
2. Run with `⌘R`.
3. Allow notifications when macOS asks.
4. *(Optional, recommended)* Open **Settings** (`⌘,`), enter a contact email or URL for MusicBrainz, and click **Test connections**. Without it the app uses iTunes only, so you won't see release types from MusicBrainz or dates that are only announced there.
5. Press `⌘N`, search for an artist, and click **Follow**.

### Where data lives
All data stays locally in ReleaseGlass.store inside the app's sandbox container. Outgoing network requests go strictly to itunes.apple.com, musicbrainz.org, coverartarchive.org, api.deezer.com (for artist avatars, loaded directly and never stored), and GitHub (daily update checks in signed release builds).

---

## Data sources and etiquette

- **Apple iTunes Search API**: public and unauthenticated. Apple limits it to about 20 requests per minute per IP without documenting the limit, and Release Glass stays under it.
- **MusicBrainz**: free for non-commercial use. Release Glass sends `ReleaseGlass/<version> ( <your contact> )` as its User-Agent and stays within MusicBrainz's one-request-per-second limit.
- **Cover Art Archive**: used only for artwork when iTunes has none.
- **Deezer**: Public and unauthenticated; used for artist avatars (throttled to 4 requests/second).

Release Glass is not affiliated with or endorsed by Apple, the MetaBrainz Foundation, Spotify, or Deezer.

---

## License

Release Glass is licensed under the **GNU General Public License, version 3 only** (`GPL-3.0-only`).
See [`LICENSE`](LICENSE) for the full text.

The app carries [Sparkle](https://sparkle-project.org), under its own license, whose text is in
the app beside its own, in `Contents/Resources/LICENSE-Sparkle`.
