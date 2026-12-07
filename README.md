<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="BetterTorrent icon">
</p>

<h1 align="center">BetterTorrent</h1>

<p align="center">The torrent app your Mac deserves. Fast, quiet, and built to feel right at home.</p>

<p align="center">
  <img src="docs/screenshots/main.png" width="800" alt="BetterTorrent showing a list of torrents with the inspector open">
</p>

## Why BetterTorrent

- **Made for Mac.** Nothing else. It looks and works the way your Mac does.
- **Fast.** Opens instantly and stays light in the background.
- **Everything you need.** Pick which files to download, set speed limits, schedule quiet hours, and share your own files.
- **Out of the way.** Lives in the menu bar and tells you when downloads finish.
- **Free and open source.** No ads. No tracking. No bundled extras.

## Download

Download the latest `.dmg` from [Releases](https://github.com/seanghay/BetterTorrent/releases), open it, and drag BetterTorrent to Applications. It updates itself after that.

Requires macOS 15 or later. Runs natively on Apple silicon and Intel.

## Build it yourself

You need Xcode and [Homebrew](https://brew.sh).

```sh
brew install xcodegen cmake boost
./scripts/build-libtorrent.sh
./scripts/build-app.sh
```

The app lands in `build/Release`. The first build takes about ten minutes.

## Credits

Powered by [libtorrent](https://libtorrent.org) and [Sparkle](https://sparkle-project.org).
