# Homebrew cask for a tap ("brew install --cask philoni/hoku/hoku").
# On each release: set version and sha256 (dist/Hoku-<version>.dmg.sha256).
cask "hoku" do
  version "0.9.2"
  sha256 "586802967ebba50c922a235fd7a5f0dac41039d6d7e8aa87622d6aeccc3b8fd0"

  url "https://github.com/Philoni/hoku/releases/download/v#{version}/Hoku-#{version}.dmg"
  name "Hoku"
  desc "Menu bar app for Philips Hue lights"
  homepage "https://philoni.github.io/hoku/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sequoia

  app "Hoku.app"

  zap trash: [
    "~/Library/Application Support/Hoku",
    "~/Library/Preferences/io.github.philoni.hoku.plist",
  ]

  caveats <<~EOS
    Hoku is signed with its own certificate, not notarized by Apple.
    On first launch: System Settings → Privacy & Security → Open Anyway.
  EOS
end
