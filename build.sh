#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"

echo "==> Verifying zero SwiftUI references..."
if grep -rn "SwiftUI" Sources/ ; then
  echo "ERROR: SwiftUI reference found!"
  exit 1
fi

BUILD_DIR="$(mktemp -d "$PROJECT_DIR/.launcher-build.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT
APP_BUNDLE="$BUILD_DIR/Launcher.app"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

echo "==> Compiling Launcher (Release, pure AppKit via swiftc)..."
SDK_PATH="$(xcrun --show-sdk-path)"
SWIFT_FILES=()
while IFS= read -r f; do
  SWIFT_FILES+=("$f")
done < <(find Sources/Launcher -name '*.swift' | sort)

ARCHITECTURES=("$(uname -m)")
if [[ "${1:-}" == "--universal" ]]; then
  ARCHITECTURES=(arm64 x86_64)
fi

BINARIES=()
for arch in "${ARCHITECTURES[@]}"; do
  BINARY="$BUILD_DIR/Launcher-$arch"
  swiftc \
    -O \
    -whole-module-optimization \
    -sdk "$SDK_PATH" \
    -target "$arch-apple-macosx13.0" \
    -framework AppKit \
    -framework QuartzCore \
    -framework ServiceManagement \
    -o "$BINARY" \
    "${SWIFT_FILES[@]}"
  BINARIES+=("$BINARY")
done
xcrun lipo -create "${BINARIES[@]}" -output "$APP_BUNDLE/Contents/MacOS/Launcher"

# Generate the bundled icon from Launcher's own vector artwork and default preferences.
# IconRenderer requests the Apple system icon at runtime when the local OS supplies it.
echo "==> Generating AppIcon.icns..."
ICON_GEN_SRC="$BUILD_DIR/gen_launcher_icon.swift"
ICON_GEN_BIN="$BUILD_DIR/gen_launcher_icon"

ICON_SET="$BUILD_DIR/AppIcon.iconset"
mkdir -p "$ICON_SET"

cat > "$ICON_GEN_SRC" << 'SWIFT'
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
struct GenerateLauncherIcon {
    static func main() throws {
        let defaults = LauncherPreferences()
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let suffix = scale == 2 ? "@2x" : ""
                let url = directory.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
                guard let image = DockIconArtwork.render(style: defaults.dockIconStyle,
                                                         darkVariant: defaults.alwaysUseDarkDockVariant,
                                                         pixels: points * scale),
                      let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                    throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
                }
                CGImageDestinationAddImage(destination, image, nil)
                guard CGImageDestinationFinalize(destination) else {
                    throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
                }
            }
        }
    }
}
SWIFT

swiftc -sdk "$SDK_PATH" -framework AppKit -framework CoreGraphics -framework ImageIO -framework UniformTypeIdentifiers \
  Sources/Launcher/Core/Models/LauncherModels.swift Sources/Launcher/Services/Rendering/DockIconArtwork.swift "$ICON_GEN_SRC" \
  -o "$ICON_GEN_BIN"
"$ICON_GEN_BIN" "$ICON_SET"
if ! iconutil -c icns "$ICON_SET" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns" 2>/dev/null; then
  if [[ -f "$PROJECT_DIR/Launcher.app/Contents/Resources/AppIcon.icns" ]]; then
    echo "==> iconutil restricted in current environment; reusing existing AppIcon.icns..."
    cp "$PROJECT_DIR/Launcher.app/Contents/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
  else
    echo "ERROR: iconutil failed and no existing AppIcon.icns found."
    exit 1
  fi
fi

cat > "$APP_BUNDLE/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Launcher</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.Launcher</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Launcher</string>
    <key>CFBundleDisplayName</key>
    <string>Launcher</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.1</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
PLIST

echo "==> Ad-hoc signing Launcher.app..."
codesign --force --deep --sign - "$APP_BUNDLE"

DESTINATION="$PROJECT_DIR/Launcher.app"
if [[ -d "$DESTINATION" ]]; then
  mv "$DESTINATION" "$BUILD_DIR/Previous.app"
fi
if ! mv "$APP_BUNDLE" "$DESTINATION"; then
  if [[ -d "$BUILD_DIR/Previous.app" ]]; then
    mv "$BUILD_DIR/Previous.app" "$DESTINATION"
  fi
  exit 1
fi

echo "==> Done! Built $DESTINATION"
