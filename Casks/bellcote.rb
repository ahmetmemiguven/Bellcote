# Homebrew Cask for Bellcote. This repository doubles as its own tap:
#   brew tap ahmetmemiguven/bellcote https://github.com/ahmetmemiguven/Bellcote
#   brew install --cask ahmetmemiguven/bellcote/bellcote
# The release workflow opens a pull request that bumps `version` and `sha256`
# after every vX.Y.Z release (scripts/update-cask.sh), so do not edit them by hand.
cask "bellcote" do
  version "1.0.3"
  sha256 "792fde5cea3c2e186aabf51d53293c768b92cc6823d1e2398b906be9f7abd16c"

  url "https://github.com/ahmetmemiguven/Bellcote/releases/download/v#{version}/Bellcote-#{version}.dmg"
  name "Bellcote"
  desc "Native menu bar client for WhatsApp"
  homepage "https://github.com/ahmetmemiguven/Bellcote"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :tahoe

  app "Bellcote.app"

  # The app can update itself through Sparkle, but only when the user turns on
  # automatic checks, so `auto_updates` stays off and `brew upgrade` keeps working.
  uninstall quit: "io.github.ahmetmemiguven.bellcote"

  zap trash: [
    "~/Library/Caches/io.github.ahmetmemiguven.bellcote",
    "~/Library/HTTPStorages/io.github.ahmetmemiguven.bellcote",
    "~/Library/HTTPStorages/io.github.ahmetmemiguven.bellcote.binarycookies",
    "~/Library/Preferences/io.github.ahmetmemiguven.bellcote.plist",
    "~/Library/Saved Application State/io.github.ahmetmemiguven.bellcote.savedState",
    "~/Library/WebKit/io.github.ahmetmemiguven.bellcote",
  ]
end
