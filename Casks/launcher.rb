cask "launcher" do
  version "1.0.0"
  sha256 "298cca607df5ca9050e01a2c71083b34890a51de361e00e04e33b3ff2af35cef"

  url "https://github.com/1xdali/Launcher/releases/download/v#{version}/Launcher-#{version}.zip"
  name "Launcher"
  desc "Native macOS application launcher"
  homepage "https://github.com/1xdali/Launcher"

  depends_on macos: ">= :ventura"

  app "Launcher.app"
end
