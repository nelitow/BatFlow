# Template for nelitow/homebrew-tap. The release workflow fills in version and
# sha256 and attaches the result to each release as batflow.rb. See RELEASING.md.
cask "batflow" do
  version "0.0.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/nelitow/BatFlow/releases/download/v#{version}/BatFlow-macOS.zip"
  name "BatFlow"
  desc "Notch panel with live power, battery and temperature readings"
  homepage "https://github.com/nelitow/BatFlow"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "BatFlow.app"

  uninstall quit: "com.nelitojr.BatFlow"

  zap trash: [
    "~/Library/Caches/com.nelitojr.BatFlow",
    "~/Library/HTTPStorages/com.nelitojr.BatFlow",
    "~/Library/Preferences/com.antigravity.BatFlow.plist",
    "~/Library/Preferences/com.nelitojr.BatFlow.plist",
  ]
end
