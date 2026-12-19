#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"

if [[ ! -d "$PROJECT_DIR/Launcher.app" ]] || [[ "${1:-}" == "--build" ]]; then
  bash "$PROJECT_DIR/build.sh" --universal
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PROJECT_DIR/Launcher.app/Contents/Info.plist")"
DMG_NAME="Launcher-${VERSION}.dmg"
STAGE_DIR="$(mktemp -d "$PROJECT_DIR/.launcher-build.dmg.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

cp -R "$PROJECT_DIR/Launcher.app" "$STAGE_DIR/"
ln -s /Applications "$STAGE_DIR/Applications"

rm -f "$PROJECT_DIR/$DMG_NAME"
hdiutil create -volname "Launcher" -srcfolder "$STAGE_DIR" -ov -format UDZO "$PROJECT_DIR/$DMG_NAME"
echo "==> Created $PROJECT_DIR/$DMG_NAME"
