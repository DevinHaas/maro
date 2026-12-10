# Contributing to Maro

Thanks for helping. Bug reports, fixes and small, focused features are welcome.
For anything large, open an issue first so we can agree on the approach.

## Set up

You need macOS 13.5 or later on Apple silicon, Xcode with Swift 6, and Python 3.

```sh
git clone https://github.com/DevinHaas/maro.git
cd maro
swift build
swift test --no-parallel
```

To run the app with real playback, build a bundle as described in
[Build from source](README.md#build-from-source).

## Making a change

1. Fork the repository and create a branch from `main`.
2. Keep the change focused. Match the style of the surrounding code.
3. Add or update a test in `Tests/` when you change behavior.
4. Run `swift test --no-parallel` and `python3 scripts/check-sketchybar-renderer.py`.
5. Add a line under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md) if users will notice the change.
6. Open a pull request and fill in the template.

Commit messages use [Conventional Commits](https://www.conventionalcommits.org/)
(`feat:`, `fix:`, `docs:` and so on).

## Project rules

- New controls start as a `CommandName` in `Sources/MaroCore/CommandProtocol.swift`.
  `maroctl`, SketchyBar and Raycast all call through it.
- The Raycast extension in `raycast/` uses npm and commits `package-lock.json`.
  Do not add other lockfiles there.
- Never commit credentials. Google OAuth JSON files (`client_secret_*.json`) are ignored by Git.

## Releasing (maintainers)

1. Update `VERSION` and move the `Unreleased` notes in `CHANGELOG.md` under the new version.
2. Commit, then tag and push: `git tag v$(cat VERSION) && git push origin main --tags`.
3. The Release workflow builds `Maro-arm64.zip`, publishes the GitHub release with
   the changelog notes, and the Homebrew cask picks it up automatically.
