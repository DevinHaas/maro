cask "maro" do
  # ponytail: tracks the newest GitHub release, so no workflow has to commit checksums back.
  # Pin version and sha256 here if Maro ever moves into a shared tap.
  version :latest
  sha256 :no_check

  url "https://github.com/DevinHaas/maro/releases/latest/download/Maro-arm64.zip"
  name "Maro"
  desc "YouTube and Spotify music player with a SketchyBar integration"
  homepage "https://github.com/DevinHaas/maro"

  depends_on arch: :arm64
  depends_on macos: ">= :ventura"

  app "Maro.app"
  binary "#{appdir}/Maro.app/Contents/MacOS/maroctl"

  zap trash: [
    "~/Library/Application Support/Maro",
    "~/Library/Caches/Maro",
  ]

  caveats <<~EOS
    Maro is open source and ad-hoc signed, not notarized by Apple. The first time
    you open it, macOS blocks it. Allow it once in
      System Settings → Privacy & Security → Open Anyway
    or remove the quarantine flag yourself:
      xattr -dr com.apple.quarantine "#{appdir}/Maro.app"

    Updates: brew upgrade --cask --greedy maro
    SketchyBar setup: https://github.com/DevinHaas/maro#sketchybar
  EOS
end
