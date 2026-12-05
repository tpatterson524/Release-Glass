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

---

## What it is

Release Glass keeps track of the artists you follow. Follow an artist and the app pulls their
discography (albums, EPs, singles, live records, soundtracks, and more), watches for **announced
future releases**, and sends a notification on the morning a record comes out.

Each part of the GitHub description maps to a specific piece of the app:

| Description | What it means in the code |
|---|---|
| **Native macOS** | A pure SwiftUI app for macOS 26+, using AppKit only for image decoding and for starting hidden at login. Sandboxed, outgoing network only, with a hidden title bar and standard menu commands (`⌘N` to follow an artist, `⌘,` for Settings). |
| **Discography *and* upcoming-release tracker** | It merges each followed artist's back catalogue with announced dates into one timeline, with **Upcoming**, **New**, **All Releases**, and **Artists** views. |
| **SwiftUI** | Every screen: the sidebar, the release grid, the artist search sheet, the release detail sheet, and Settings. |
| **SwiftData** | A local `@Model` store for `Artist` and `Release`, written by a background `@ModelActor` so syncing never blocks the UI. |
| **Liquid Glass** | System `glassEffect` / `GlassEffectContainer` for controls and plates, plus a custom glass card for album artwork. |
| **Zero-auth iTunes + MusicBrainz metadata** | Two public catalogs with no accounts, logins, or API keys. iTunes works immediately. MusicBrainz only asks for a contact string to put in the User-Agent. |
| **Dynamic artwork color palettes** | Each cover is sampled down to four vibrant colors that tint its card and drive an animated mesh-gradient backdrop. |
| **Release-day notifications** | Local notifications at **9:00 AM on release day**, re-checked after every sync. |

---

## Features

### 🎵 Follow artists, get their whole catalogue
- Search artists from inside the app (`⌘N` or the **+** button). Search waits 350 ms after you stop typing so it stays under Apple's rate limit.
- Following an artist links their iTunes ID and MusicBrainz ID automatically and syncs both catalogs at the same time.
- On the first sync, releases that are already out are marked as seen, so following a band with 40 albums doesn't fill your **New** badge.

### 📅 Upcoming and new releases
- **Upcoming** lists future, same-day, and TBA releases, soonest first. TBA releases go last.
- **New** shows releases you haven't looked at yet. Clicking a card marks it as seen.
- **All Releases** shows the full discography, newest first.
- On macOS 26, a floating **Liquid Glass filter bar** narrows any view to Albums, EPs, Singles, or Live.
- Dates keep their real precision. MusicBrainz often knows only *"2027"* or *"September 2026"*, and Release Glass shows exactly that rather than inventing *"1 Sep 2026"*. A release dated only by month counts as upcoming until the month is over.

### 🔍 Release detail
Double-click a card (or choose **Show Details** from its context menu) to see:
- Large artwork over a backdrop made from that release's own colors
- Type and status badges (*Out Today*, *Upcoming*, *Date TBA*, *Released*)
- Release date with its precision (*exact day*, *month*, *year*)
- Track count, the catalogs this release was found in, and when it was last updated
- **Open in Apple Music** / **Open on MusicBrainz**, **Mark as Seen / New**, and **Hide**

### 🎨 Dynamic artwork color palettes
`PaletteExtractor` creates a palette for every cover:
1. It shrinks the artwork to a **32×32** bitmap.
2. It groups pixels into 4,096 RGB buckets (16 levels per channel).
3. It scores each bucket by how often it appears, with a bonus for **saturation** and a penalty for near-black and blown-out white.
4. It picks up to **four visually distinct colors** (minimum RGB distance 0.22). Monochrome covers still get a full palette.

The palette is **saved on the release** (`Release.paletteCSV`), so each cover is only sampled once. It tints that release's glass card, and the selected release's palette drives the **`AmbientBackdrop`**, a 3×3 `MeshGradient` that drifts slowly behind the whole window and fades between palettes when your selection changes.

### 🔔 Release-day notifications
- `NotificationScheduler` schedules a local `UNUserNotificationCenter` alert for **9:00 AM local time** on the release date.
- It only schedules releases with an **exact-day** date, from artists you still follow who have notifications turned on, and skips hidden releases.
- After every sync it rebuilds the schedule: it adds alerts for new dates, moves alerts whose dates changed, and removes alerts for releases that were hidden or unfollowed.

### 🔄 Background sync
- The app syncs when it launches (unless it synced in the last hour), and then **about every 4 hours while it is running**. Closing the window doesn't stop it; quitting does.
- macOS picks an efficient moment for each sync, so it waits rather than run on a low battery.
- **Open at login** (Settings ▸ Background) keeps the checks going after a restart. The app opens hidden, and its menu bar or Dock icon brings it back.
- A **menu bar icon** shows when the library last synced and has **Sync Now**, **Open Release Glass**, Settings, Check for Updates, and Quit. Turn it off in Settings.
- **Sync Now** in the sidebar syncs everything, and each artist row has its own refresh button.
- If one catalog fails, the sync still uses results from the other.

### ♿ Accessibility
- **Reduce Motion** stops the drifting backdrop and the hover scaling on cards.
- **Reduce Transparency** replaces the glass cards with solid backgrounds in the same tint.

---

## Zero-auth metadata: how the two catalogs work together

Release Glass uses **two free, public catalogs**. Neither needs an account, OAuth, or a paid key.

| | **Apple iTunes Search API** | **MusicBrainz** |
|---|---|---|
| Setup | None. Works immediately. | Optional: add a contact email or URL in **Settings** (`⌘,`). MusicBrainz requires one in the User-Agent. |
| Best for | Catalog discographies, **exact** release and pre-order dates, **1000×1000** artwork, Apple Music links | Reliable artist IDs (MBIDs), **accurate release types**, and **dates announced early** (often only a year or month) |
| Artwork | Apple's `100x100bb` thumbnail URL rewritten to `1000x1000bb` | Cover Art Archive (`front-500`) as a fallback |
| Rate limiting | About 20 requests/min per IP. Requests are spaced **3.1 s** apart, and 403/429 responses are retried with backoff. | About 1 request/sec. Requests are spaced **1.1 s** apart, and 503 responses are retried with backoff. |

The same album often comes back from both catalogs. `ReleaseStore` merges the two copies using a
**normalized key** (artist + title with case, accents, punctuation, and Apple's `" - Single"` / `" - EP"` suffixes removed) and these rules:

| Field | Which value wins |
|---|---|
| **Release date** | The more precise date wins (day > month > year). When both are equally precise, **iTunes** wins. |
| **Release type** | **MusicBrainz** wins (secondary types such as *Live*, *Compilation*, and *Soundtrack* take priority). Otherwise the app guesses the type from the iTunes title and track count. |
| **Artwork** | **iTunes** 1000×1000 art replaces Cover Art Archive art once. A new artwork URL resets the saved palette. |
| **Track count / store link** | The first catalog to supply one wins. |

Merging can run any number of times, so repeat syncs only add new releases and correct existing ones.

---

## Architecture

```mermaid
flowchart LR
    subgraph UI["SwiftUI (MainActor)"]
        MCV[MainContentView] --> SB[SidebarView]
        MCV --> RC[ReleaseCardView]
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
        RC --> PE[PaletteExtractor]
    end

    subgraph Persistence
        RS[(ReleaseStore<br/>@ModelActor)] --> SD[(SwiftData<br/>ReleaseGlass.store)]
    end

    SE -->|ProviderRelease DTOs| RS
    UI -->|@Query| SD
    NS --> SD
```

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
Everything is stored locally in a SwiftData store named `ReleaseGlass.store` inside the app's
sandbox container. Nothing is sent anywhere except catalog lookups to `itunes.apple.com`,
`musicbrainz.org`, and `coverartarchive.org`, and, in a published release, a daily update
check with GitHub.

---

## Data sources and etiquette

- **Apple iTunes Search API**: public and unauthenticated. Apple limits it to about 20 requests per minute per IP without documenting the limit, and Release Glass stays under it.
- **MusicBrainz**: free for non-commercial use. Release Glass sends `ReleaseGlass/<version> ( <your contact> )` as its User-Agent and stays within MusicBrainz's one-request-per-second limit.
- **Cover Art Archive**: used only for artwork when iTunes has none.
- **Deezer**: public and unauthenticated, used for artist photos (throttled to 4 requests per second, well under Deezer's 50-requests-per-5-seconds limit). Photos are loaded directly from Deezer and never stored.

Release Glass is not affiliated with or endorsed by Apple, the MetaBrainz Foundation, or Deezer.

---

## License

Release Glass is licensed under the **GNU General Public License, version 3 only** (`GPL-3.0-only`).
See [`LICENSE`](LICENSE) for the full text.

The app carries [Sparkle](https://sparkle-project.org), under its own license, whose text is in
the app beside its own, in `Contents/Resources/LICENSE-Sparkle`.
