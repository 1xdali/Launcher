cask "launcher" do
  version "1.0.1"
  sha256 "d75a4508c383cc4c16530ec9201ca29bab066f283104d83b5e69065cba65181f"

  url "https://github.com/1xdali/Launcher/releases/download/v#{version}/Launcher-#{version}.zip"
  name "Launcher"
  desc "Native macOS application launcher"
  homepage "https://github.com/1xdali/Launcher"

  depends_on macos: :ventura

  app "Launcher.app"
end
