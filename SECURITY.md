# Security policy

## Supported versions

Only the latest release receives security fixes.

## Reporting a vulnerability

Please do not open a public issue. Use GitHub's
[private vulnerability reporting](https://github.com/DevinHaas/maro/security/advisories/new)
instead. You should get a reply within a week.

Useful details: the Maro version (`maroctl --version`), your macOS version, the
steps to reproduce, and what an attacker could do.

## What Maro stores

- OAuth tokens for YouTube and Spotify are kept in the macOS Keychain.
- Playback state, favorites and mixes are JSON files in `~/Library/Application Support/Maro`.
- Maro talks only to YouTube, Google, Spotify and the local `maroctl` socket.
