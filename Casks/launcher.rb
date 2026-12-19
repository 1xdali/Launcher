cask "launcher" do
  version "1.0.4"
  sha256 "f50a36785eda3ceff59e6bdc058be60ef5e94ee783e4131d8a26551a895fb0bc"

  url "https://github.com/1xdali/Launcher/releases/download/v#{version}/Launcher-#{version}.zip"
  name "Launcher"
  desc "Native macOS application launcher"
  homepage "https://github.com/1xdali/Launcher"

  depends_on macos: :ventura

  app "Launcher.app"
end
