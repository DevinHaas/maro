# Changelog

All notable changes to Maro are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and Maro uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html). The version lives in
[`VERSION`](VERSION); release tags are `v` plus that version.

## [Unreleased]

## [0.2.1] - 2027-01-01

### Added

- A three-step guide for connecting Spotify: create the developer app, copy the
  Redirect URI with one click, then paste the Client ID. It replaces the single
  Client ID dialog. See [docs/SPOTIFY.md](docs/SPOTIFY.md).

### Changed

- Search lists YouTube results first, with Spotify results below them.

### Fixed

- The Raycast extension finds the Homebrew `maroctl` by default, and when its
  saved path no longer exists.
- ⌘V, ⌘C, ⌘X, ⌘A and ⌘Z now work in Maro's text fields, including inside sheets.
- The SketchyBar item shows Spotify tracks. It used to keep the last YouTube title.
- The Spotify app stays in the background when Maro has to start it.
- The thumbs of the timeline and volume sliders sit on their track again on
  current macOS.

## [0.2.0] - 2026-12-10

### Added

- Spotify search, your own Spotify playlists (read-only), and playback through the
  Spotify desktop app. See [docs/SPOTIFY.md](docs/SPOTIFY.md).
- Mixes: playlists saved on this Mac that hold YouTube videos and Spotify tracks.
  Playback switches between the two sources automatically.
- Account menu entries to connect, reconnect and disconnect Spotify.
- `maroctl --version`.
- Prebuilt, ad-hoc signed releases on GitHub and a Homebrew cask.
- The SketchyBar plugin now ships inside `Maro.app`.

### Fixed

- A data-race compile error in seeking with Swift 6.4.
- A compiler crash in the keyboard shortcuts panel.

## 0.1.0 - 2026-10-15

First version.

### Added

- Native SwiftUI library: Home, search with live previews, Favorites, and playlist
  detail with drag reordering.
- YouTube playback through a bundled, pinned yt-dlp worker with segmented audio
  and prefetching of hovered and upcoming tracks.
- Personal YouTube playlists over OAuth (create, rename, delete, add, remove, reorder).
- SketchyBar item and native player card, notch-aware.
- `maroctl` command-line control and a Raycast extension.
- Vim navigation, ⌘K search and a keyboard shortcuts panel.

[Unreleased]: https://github.com/DevinHaas/maro/compare/v0.2.1...HEAD
[0.2.1]: https://github.com/DevinHaas/maro/releases/tag/v0.2.1
[0.2.0]: https://github.com/DevinHaas/maro/releases/tag/v0.2.0
