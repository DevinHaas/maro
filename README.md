sh<div align="center">

# Maro

**A native macOS music player for YouTube and Spotify, built to live in your SketchyBar.**

[![Latest release](https://img.shields.io/github/v/release/DevinHaas/maro?label=release&color=7fd1ae)](https://github.com/DevinHaas/maro/releases/latest)
[![CI](https://github.com/DevinHaas/maro/actions/workflows/ci.yml/badge.svg)](https://github.com/DevinHaas/maro/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![macOS 13.5+](https://img.shields.io/badge/macOS-13.5%2B-black?logo=apple)
![Apple silicon](https://img.shields.io/badge/Apple%20silicon-arm64-black)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)

<img src="docs/images/home.png" alt="Maro's home screen with the library sidebar, playlist shortcuts and the bottom player" width="900">

</div>

Maro plays music from YouTube and Spotify in one library. Search both, build
**mixes** that combine them, and control everything from the menu bar, the
keyboard, the command line or Raycast. It is written in SwiftUI, has no Electron
and no account of its own, and keeps your data on your Mac.

## Contents

- [Features](#features)
- [Screenshots](#screenshots)
- [Install](#install)
- [Getting started](#getting-started)
- [SketchyBar](#sketchybar)
- [Command line: `maroctl`](#command-line-maroctl)
- [Raycast](#raycast)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Build from source](#build-from-source)
- [How it works](#how-it-works)
- [Versioning and releases](#versioning-and-releases)
- [Contributing](#contributing)
- [License and acknowledgments](#license-and-acknowledgments)

## Features

- **YouTube audio, fast.** Streams audio only, starts long recordings without a
  full download, and warms the track you hover or play next, so most clicks start
  in about 50 ms.
- **Spotify next to YouTube.** Search Spotify, open your own Spotify playlists, and
  play tracks through the Spotify desktop app. *Requires Spotify Premium.*
- **Mixes.** Playlists saved on your Mac that hold YouTube videos and Spotify
  tracks together. Maro switches source automatically between tracks.
- **Your YouTube playlists.** Connect your account to create, rename, reorder and
  edit private playlists. Changes are saved to YouTube.
- **SketchyBar player.** A now-playing item that scrolls long titles, with a native
  player card for transport, volume and favorites. Notch-aware on MacBooks.
- **Keyboard first.** ⌘K search, Vim navigation (`h` `j` `k` `l`), Space to play or
  pause, arrow keys to seek, and a searchable shortcuts panel (`?`).
- **Scriptable.** `maroctl` prints one JSON line per command and launches Maro if
  needed. A Raycast extension is included.
- **Favorites** saved locally, independent of any account.

## Screenshots

| Search YouTube and Spotify | Playlist detail |
| --- | --- |
| <img src="docs/images/search.png" alt="Search results for jazz with play, favorite and more buttons on each row"> | <img src="docs/images/playlist.png" alt="Playlist detail with cover, track list and drag handles"> |
| **Favorites** | **Search preview** |
| <img src="docs/images/favorites.png" alt="Favorites list saved on this Mac"> | <img src="docs/images/preview.png" alt="Search suggestions appearing under the search field"> |

| SketchyBar player card | Favorites in the card |
| --- | --- |
| <img src="docs/images/player-card.png" alt="Compact player card with artwork, transport controls, progress and volume" width="420"> | <img src="docs/images/player-card-favorites.png" alt="Player card showing the favorites list" width="420"> |

## Install

Maro runs on **macOS 13.5 or later on Apple silicon**.

### Homebrew (recommended)

```sh
brew tap DevinHaas/maro https://github.com/DevinHaas/maro
brew install --cask DevinHaas/maro/maro
```

This installs `Maro.app` into `/Applications` and links `maroctl` into your PATH.
To update later: `brew upgrade --cask --greedy maro`.

### Download

1. Download `Maro-arm64.zip` from the [latest release](https://github.com/DevinHaas/maro/releases/latest).
2. Unzip it and move `Maro.app` to `/Applications`.
3. Optional: link the CLI with
   `ln -s /Applications/Maro.app/Contents/MacOS/maroctl /opt/homebrew/bin/maroctl`.

Each release also lists a `.sha256` file you can check with `shasum -a 256 -c`.

### First launch

Releases are **ad-hoc signed and not notarized** by Apple, so macOS blocks the
first launch. Allow Maro once:

- Open Maro, dismiss the warning, then go to **System Settings → Privacy &
  Security** and click **Open Anyway**, or
- remove the quarantine flag: `xattr -dr com.apple.quarantine /Applications/Maro.app`

You only need to do this once per installed version. If you prefer, [build Maro
from source](#build-from-source) instead.

> **Why no App Store or TestFlight?** Apple requires App Store and TestFlight
> apps to run in the App Sandbox, which blocks Maro's bundled YouTube extractor,
> its local `maroctl` socket and its SketchyBar integration. App Review guidelines
> also rule out downloading YouTube media. Maro is therefore distributed directly.

## Getting started

1. **Open Maro.** It runs as a menu-bar style app without a Dock icon. The library
   window opens on launch and whenever you open Maro again.
2. **Search** with ⌘K. Press Return or click a result to play it.
3. **Connect YouTube** (optional) to see and edit your playlists. Open the account
   menu (person icon) and follow [docs/YOUTUBE_PLAYLISTS.md](docs/YOUTUBE_PLAYLISTS.md).
   You create your own free Google OAuth client; Maro has no server.
4. **Connect Spotify** (optional, Premium) to search Spotify and build mixes. Follow
   [docs/SPOTIFY.md](docs/SPOTIFY.md). You create your own free Spotify developer app.
5. **Create a mix** with **+** in the library and add tracks from either source with
   **Add to playlist…**.

Your data stays on your Mac: tokens in the Keychain, playback state, favorites and
mixes in `~/Library/Application Support/Maro`, artwork in `~/Library/Caches/Maro`.

## SketchyBar

Maro adds a now-playing item to [SketchyBar](https://github.com/FelixKratz/SketchyBar).
Click it while idle to search; click it while a track is loaded to open the native
player card. Long titles scroll in place. On a notched display the item sits left of
the notch; otherwise it is centered. Maro only adds `maro.*` items and never changes
your other items.

### Homebrew or download installs

The plugin ships inside the app. Add these lines to `~/.config/sketchybar/sketchybarrc`
after your other items:

```sh
# Maro
export MAROCTL=/Applications/Maro.app/Contents/MacOS/maroctl
/usr/bin/python3 /Applications/Maro.app/Contents/Resources/sketchybar/maro.py register
```

Then reload the bar with `sketchybar --reload`. Python 3 comes with the Xcode
Command Line Tools (`xcode-select --install`).

### Installs from source

[`scripts/install.py`](scripts/install.py) copies a standalone bundle, a `maroctl`
wrapper and the plugin into a folder you choose, and prints the line to add:

```sh
python3 scripts/install.py install --app /path/to/Maro.app --prefix "$HOME/Applications/Maro Local"
# Installed: /Users/you/Applications/Maro Local
# SketchyBar source line: source '/Users/you/Applications/Maro Local/sketchybar/maro.sh'
```

Add that `source` line yourself, or let Maro append it inside a `# BEGIN MARO` /
`# END MARO` block. It makes a backup first and refuses to touch a config it does
not understand:

```sh
python3 scripts/enable-bar.py --config ~/.config/sketchybar/sketchybarrc \
  --module "$HOME/Applications/Maro Local/sketchybar/maro.sh"
```

The installer also supports `rollback` and `uninstall`; see [docs/INSTALLATION.md](docs/INSTALLATION.md).

### How updates reach the bar

Maro triggers the SketchyBar event `maro_state_changed` whenever playback,
favorites or errors change, coalesced to one update every 150 ms. Position ticks
do not redraw the bar. The plugin then reads one fresh snapshot from `maroctl`.

### Options

Set these in `sketchybarrc` before the Maro lines:

| Variable | Default | Purpose |
| --- | --- | --- |
| `MAROCTL` | `~/.local/bin/maroctl` | The `maroctl` executable the plugin calls |
| `MARO_PYTHON` | `/usr/bin/python3` | Python used to run the plugin |
| `SKETCHYBAR_BIN` | Homebrew's `sketchybar` | SketchyBar executable the plugin calls |
| `MARO_APP_BUNDLE` | found by bundle ID | Which `Maro.app` `maroctl` launches |
| `MARO_SOCKET` | `~/Library/Application Support/Maro/maro.sock` | Talk to an isolated development instance |

The app finds SketchyBar in `/opt/homebrew/bin` or `/usr/local/bin`; set
`MARO_SKETCHYBAR` in the app's environment to use another path. If SketchyBar
is not installed, Maro works normally without it.

More detail: [integrations/sketchybar/README.md](integrations/sketchybar/README.md).

## Command line: `maroctl`

```sh
maroctl status                     # playback snapshot as JSON
maroctl toggle                     # play or pause
maroctl next | previous | replay
maroctl search                     # open the library window with search focused
maroctl player                     # toggle the compact player card
maroctl select VIDEO_ID            # play a track Maro already knows
maroctl favorite toggle VIDEO_ID
maroctl --version
```

Every command prints one JSON line and exits non-zero on failure. If Maro is not
running, `maroctl` launches it in the background and retries once. It never
repeats an action after a lost response.

## Raycast

The [`raycast/`](raycast) folder contains a Raycast extension with Now Playing,
Favorites, Play/Pause, Next and Previous commands. Import it with:

```sh
cd raycast
npm install
npm run dev
```

It uses `/opt/homebrew/bin/maroctl` by default. For other installs, set the
extension's **maroctl Path** preference to your `maroctl`.

## Keyboard shortcuts

| Action | Keys |
| --- | --- |
| Search | ⌘K |
| Show keyboard shortcuts | ? |
| Play or pause | Space |
| Seek back / forward 5 seconds | ← / → |
| Move focus (Vim) | H J K L |
| Activate focused item | Return |
| Close panel or hide window | Esc |
| Move focus | Tab / ⇧Tab |

## Build from source

Requirements: Apple silicon, macOS 13.5+, Xcode with Swift 6, Python 3.

```sh
git clone https://github.com/DevinHaas/maro.git
cd maro
swift build
swift test --no-parallel
```

### Run a standalone app

A standalone bundle includes pinned, checksum-verified copies of yt-dlp, Node.js
and a Python runtime. Fetch them once, then bundle:

```sh
python3 scripts/fetch-extractor.py
python3 scripts/fetch-runtime.py
python3 scripts/fetch-worker.py
swift build -c release
python3 scripts/bundle-development-app.py "$(swift build -c release --show-bin-path)" dist/Maro.app --standalone
open dist/Maro.app
```

The fetch scripts download only the exact versions pinned in [`Resources/`](Resources)
and refuse anything else. The app never updates executables itself.

### Develop against an isolated instance

These environment variables keep development runs away from your real data:

| Variable | Purpose |
| --- | --- |
| `MARO_DATA_DIRECTORY` | Absolute path for state, favorites, mixes and the socket |
| `MARO_EXTRACTOR`, `MARO_NODE` | Use extractor and Node paths outside the bundle |
| `MARO_SOCKET` | Socket for `maroctl` (or pass `--socket /abs/path/maro.sock`) |
| `MARO_APP_BUNDLE` | The `Maro.app` that `maroctl` launches |

Without `--standalone`, the bundler creates a lighter development bundle that
relies on `MARO_EXTRACTOR` and `MARO_NODE`.

## How it works

```text
Sources/
  MaroCore/   playback engine, controller, YouTube/Spotify clients, playlists, socket protocol
  MaroApp/    SwiftUI app: library window, bottom player, player card, SketchyBar notifier
  MaroCLI/    maroctl
integrations/sketchybar/   bar item and Python plugin
raycast/                   Raycast extension
scripts/                   bundling, installer, pinned-tool fetchers, checks
```

- **One controller.** The app, the player card, SketchyBar and `maroctl` all talk to
  the same `MaroController` through a local Unix socket, so they always agree on what
  is playing.
- **YouTube** search and stream resolution run in one long-lived, bundled Python and
  yt-dlp worker. AVFoundation plays the audio, with a short forward buffer.
- **Spotify** search and playlists use the Spotify Web API with PKCE (no client
  secret). Audio plays in the Spotify desktop app, which Maro drives over AppleScript.
- **Mixes** are a small JSON file. Playback switches engines per track.

## Versioning and releases

Maro follows [Semantic Versioning](https://semver.org). The version lives in
[`VERSION`](VERSION) and is stamped into the app's `Info.plist`; check yours with
`maroctl --version`. Changes are listed in [CHANGELOG.md](CHANGELOG.md).

Pushing a tag `vX.Y.Z` that matches `VERSION` runs the
[Release workflow](.github/workflows/release.yml), which builds the standalone
app, zips it, and publishes a GitHub release with the changelog notes. The
Homebrew cask always installs the newest release.

## Contributing

Issues and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md)
first, and report security problems as described in [SECURITY.md](SECURITY.md).
This project follows a [code of conduct](CODE_OF_CONDUCT.md).

## License and acknowledgments

Maro is released under the [MIT License](LICENSE).

Release builds bundle these projects under their own licenses, listed in
[Resources/THIRD_PARTY_NOTICES.md](Resources/THIRD_PARTY_NOTICES.md) and shipped
inside the app:

- [yt-dlp](https://github.com/yt-dlp/yt-dlp)
- [Node.js](https://nodejs.org)
- [CPython](https://www.python.org) via [python-build-standalone](https://github.com/astral-sh/python-build-standalone)
- [JetBrains Mono](https://www.jetbrains.com/lp/mono/) (SIL Open Font License)

Thanks to [SketchyBar](https://github.com/FelixKratz/SketchyBar) and
[Raycast](https://www.raycast.com).

Maro is not affiliated with or endorsed by YouTube, Google or Spotify. Use it in
line with their terms of service.
