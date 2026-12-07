# BetterTorrent — Spec

A simple, fast, native macOS BitTorrent client built with SwiftUI.

## Guiding principle: feels like an Apple app

It should be indistinguishable from an app Apple ships (think Finder, Mail, Activity Monitor).

- **Standard controls only.** `NavigationSplitView`, `Table`, `.inspector`, `.toolbar`, `Settings` scene, `MenuBarExtra`. No custom chrome, custom title bars, or hand-drawn controls. On macOS 26 this automatically picks up Liquid Glass; on macOS 15 it looks native there too.
- **SF Symbols** for every icon. System fonts, semantic colors (`.secondary`, `.tint`), user's accent color. Full light/dark mode support.
- **Follows the Human Interface Guidelines:** sentence-case labels, standard menu structure (File / Edit / View / Torrent / Window / Help), standard shortcuts (⌘O, ⌘N, ⌘,, ⌘⌫, ⌘I, Space for Quick Look, ⌘F search).
- **Mac behaviors:** drag and drop (.torrent files, magnet text) onto the window and Dock icon; right-click context menus; multi-selection; "Show in Finder"; Quick Look of finished files; undo for remove where possible; window state restoration; Dock badge with active count and a Dock progress bar.
- **Accessibility:** VoiceOver labels on all rows and controls, Dynamic Type where macOS supports it, keyboard navigation everywhere.
- **Fast:** launches instantly, stays idle-cheap. UI refreshes at most 1×/sec from batched engine updates, with no per-row polling.

## Decisions

| Area | Decision |
|---|---|
| Engine | libtorrent-rasterbar 2.1.3 (C++, with WebTorrent), wrapped in one Objective-C++ class exposed to Swift |
| Dependency | Vendored: `scripts/build-libtorrent.sh` builds OpenSSL 3.5 + libtorrent into universal (arm64 + x86_64) static libs in `Vendor/`; Boost headers copied from Homebrew |
| Distribution | Direct download, notarized, **not sandboxed** (Hardened Runtime on) |
| Min OS | macOS 15 |
| Project | XcodeGen `project.yml`, single app target (kept flat for simplicity, per later direction) |
| State | `@Observable` models, Swift concurrency; engine alerts → single actor → batched UI snapshot |

## Features

### Core
- Add via .torrent file, magnet link, drag and drop, paste (⌘V), and the default handler for `magnet:` and `.torrent`
- **Add sheet:** save location, file selection tree, start-paused toggle, "Don't ask again"
- Pause / resume / remove (with or without data) / force recheck / force reannounce
- Queue: max active downloads/seeds, move up/down
- Per-file priority (skip / normal / high) and select/deselect
- Global and per-torrent speed limits
- Seeding goals: ratio limit and seeding time limit, then pause or remove
- Protocol: DHT, PEX, LSD, uTP, encryption (prefer/require), UPnP/NAT-PMP, BitTorrent v1 + v2 + hybrid
- Session resume: all torrents and state are restored on relaunch (libtorrent resume data)
- Move data to a new location

### Main window
- **Sidebar:** All, Downloading, Seeding, Completed, Paused, Errored (with counts); plus Trackers grouping
- **Table:** Name, Size, Progress, Status, ↓ speed, ↑ speed, ETA, Ratio, Seeds/Peers, Added; sortable, with configurable columns
- **Inspector** (⌘I), with tabs:
  - General: hash, save path, created by, comment, dates, totals, availability
  - Files: tree with progress and priority
  - Peers: IP, client, flags, progress, speeds, country (optional)
  - Trackers: status, seeds/peers, next announce; add/edit/remove
  - Pieces: compact piece map
- **Status bar:** global ↓/↑, DHT nodes, connection status, alternate-speed toggle
- Search/filter field in the toolbar

### Create torrent
- From a file or folder: trackers, web seeds, piece size (auto), private flag, comment, source, v1/v2/hybrid
- Output a .torrent file, copy the magnet link, optionally start seeding immediately

### Menu bar + scheduler
- `MenuBarExtra` showing live ↓/↑ speed; quick pause all / resume all / alternate speed toggle
- Alternate ("turtle") speed limits, manual or on a schedule (days + time range)
- Notifications: download finished, torrent error (via `UserNotifications`)
- Optional: keep running in the menu bar when the window is closed

### Settings (System Settings–style sidebar window, ⌘,)
- **General:** default save folder, incomplete folder, show add sheet, default app for magnet/.torrent, menu bar icon
- **Transfers:** queue limits, seeding goals
- **Speed:** global limits, alternate limits, schedule
- **Network:** listen port (random/fixed), UPnP/NAT-PMP, DHT/PEX/LSD, encryption mode, max connections, proxy (SOCKS5/HTTP)
- **Advanced:** network interface binding, IP filter list, cache size
- **Updates:** automatic checks and installs via Sparkle; `scripts/release.sh` publishes a release and updates `appcast.xml`

## Out of scope (v1)
Watch folders, RSS, streaming/sequential playback, search engines, web UI/remote control, App Store build.

## Architecture

```
BetterTorrent.app (SwiftUI)
  ├─ Model.swift      @Observable AppModel: torrent list, actions, settings, scheduler, dock, notifications
  ├─ Views/           ContentView, Inspector, Add/Create sheets, Settings, MenuBar
  └─ Engine/BTSession.mm   ObjC++ bridge → libtorrent (static) + OpenSSL
```

- One libtorrent session; a 1 s timer polls it on a background queue. Only torrents whose status changed are converted (`post_torrent_updates`).
- The model keeps a dictionary by info-hash and only republishes the list when something changed.
- Resume data is saved on change and on quit, to `~/Library/Application Support/BetterTorrent/`.
