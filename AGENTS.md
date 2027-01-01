# Maro

- The Raycast extension in `raycast/` uses **npm** (`npm install`, `npm run <script>`) and commits `package-lock.json`: `ray publish` rejects any other lockfile (bun, pnpm, yarn). Don't add `bun.lock` or `pnpm-lock.yaml`.
- The Raycast extension only shells out to `maroctl`; new controls start as a `CommandName` in `Sources/MaroCore/CommandProtocol.swift`, not as extension-side logic.
- Publishing always includes Homebrew, also when only the Raycast extension is published. The cask (`Casks/maro.rb`) installs the newest GitHub release, so merging or `ray publish` alone does not update it:
  1. Bump `VERSION`, move the changelog's Unreleased notes under that version, and merge to `main`. The tap reads the cask from `main`.
  2. Push the matching `vX.Y.Z` tag and wait for the Release workflow to publish `Maro-arm64.zip`.
  3. Run `brew update && brew upgrade --cask --greedy maro`, then check that `/opt/homebrew/bin/maroctl --version` prints the new version. Only then call it published.
