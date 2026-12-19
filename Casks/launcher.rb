cask "launcher" do
  version "1.0.3"
  sha256 "ddfd6186f985827a597606e55425c58ca82569743c918295520aa3b684025b52"

  url "https://github.com/1xdali/Launcher/releases/download/v#{version}/Launcher-#{version}.zip"
  name "Launcher"
  desc "Native macOS application launcher"
  homepage "https://github.com/1xdali/Launcher"

  depends_on macos: :ventura

  app "Launcher.app"
end
