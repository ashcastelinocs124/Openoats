cask "openola" do
  version "1.11.1"
  sha256 "7d519a4e4a02756f3234577b709706791aee1a689f74bbae0d9f01af30f22431"

  url "https://github.com/yazinsai/Openola/releases/download/v#{version}/Openola.dmg"
  name "Openola"
  desc "Real-time meeting copilot"
  homepage "https://github.com/yazinsai/Openola"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: ">= :sequoia"

  app "Openola.app"

  zap trash: [
    "~/Library/Application Support/Openola",
    "~/Library/Caches/com.openola.app",
    "~/Library/HTTPStorages/com.openola.app",
    "~/Library/Preferences/com.openola.app.plist",
    "~/Library/Saved Application State/com.openola.app.savedState",
    "~/Library/Caches/com.opengranola.app",
    "~/Library/HTTPStorages/com.opengranola.app",
    "~/Library/Preferences/com.opengranola.app.plist",
    "~/Library/Saved Application State/com.opengranola.app.savedState",
  ]
end
