cask "launcher" do
  version "1.0.2"
  sha256 "d1033166e69d78c8de353fed77d7902d4741b42bafe07fe85bc0836091f11929"

  url "https://github.com/1xdali/Launcher/releases/download/v#{version}/Launcher-#{version}.zip"
  name "Launcher"
  desc "Native macOS application launcher"
  homepage "https://github.com/1xdali/Launcher"

  depends_on macos: :ventura

  app "Launcher.app"
end
