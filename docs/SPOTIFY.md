# Spotify and mixed playlists

Maro plays Spotify tracks next to YouTube videos. A **mix** is a playlist saved on
this Mac that can hold both; playback switches source automatically between tracks.

## How it works

- **Search and playlists** use the Spotify Web API with your own developer app
  (Authorization Code + PKCE: Maro stores only a Client ID and refresh token, in Keychain).
- **Audio** comes from the Spotify desktop app. Maro drives it with AppleScript: it
  pauses YouTube, tells Spotify.app to play the track, follows its position, and
  pauses Spotify when the track ends before moving on. Spotify.app is launched hidden
  when needed. Maro's volume slider also sets Spotify's volume.

Spotify's 2026 rules require **Spotify Premium** on the account that owns the
developer app (Personal tier, up to 5 users). Search returns at most 10 Spotify
results, and only playlists you own or collaborate on can be opened.

## Set up once

1. Install the [Spotify desktop app](https://www.spotify.com/download/mac/) and sign in.
2. In the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard),
   create an app. Select **Web API**, and add this Redirect URI exactly:
   `http://127.0.0.1:8000/oauth/callback`
   (Maro listens on a random port; Spotify accepts any loopback port for PKCE.)
3. Copy the app's **Client ID**. No client secret is needed.
4. In Maro, open the account menu (person icon) → **Connect Spotify…**, paste the
   Client ID, and approve access in your browser.
5. The first time a Spotify track plays, macOS asks whether Maro may control Spotify.
   Allow it. To change this later: System Settings → Privacy & Security → Automation.

## Use it

- Searching shows up to 10 **Spotify** results above the YouTube results.
- **+** in the library creates a mix. Add any search result, favorite or playlist entry
  to it with **Add to playlist…**. Mixes reorder by drag like other playlists.
- Your own Spotify playlists appear in the library (read-only). Play them as they are,
  or add their tracks to a mix.
- YouTube playlists can't hold Spotify tracks; Maro offers only mixes for those.

## Limits

- Mixes live in `~/Library/Application Support/Maro/mixes.json` and are not synced.
- The library (including mixes) shows while YouTube is connected.
- Spotify may begin its own next track for a fraction of a second before Maro pauses it;
  there is no gapless handoff between sources.
- Choosing another track inside Spotify.app pauses Maro's queue instead of fighting it.
