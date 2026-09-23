#!/usr/bin/env bash
set -euo pipefail

APP_NAME="BranchSpaceApp"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"

swift build --product "$APP_NAME"
BUILD_BINARY="$(swift build --show-bin-path)/$APP_NAME"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_MACOS"
cp "$BUILD_BINARY" "$APP_MACOS/$APP_NAME"
cp "$ROOT_DIR/apps/macos/BranchSpaceApp/Info.plist" "$APP_CONTENTS/Info.plist"
chmod +x "$APP_MACOS/$APP_NAME"

# Resources: the icon, and the asset catalog carrying AccentColor.
APP_RESOURCES="$APP_CONTENTS/Resources"
mkdir -p "$APP_RESOURCES"
cp "$ROOT_DIR/apps/macos/BranchSpaceApp/Resources/BranchSpaceIcon.png" "$APP_RESOURCES/BranchSpaceIcon.png"
iconutil -c icns "$ROOT_DIR/apps/macos/BranchSpaceApp/Resources/BranchSpaceIcon.iconset" -o "$APP_RESOURCES/BranchSpaceIcon.icns"
xcrun actool "$ROOT_DIR/apps/macos/BranchSpaceApp/Resources/Assets.xcassets" --compile "$APP_RESOURCES" \
  --platform macosx --minimum-deployment-target 26.0 \
  --output-partial-info-plist "$DIST_DIR/assetcatalog-info.plist" >/dev/null

echo "Packaged $APP_BUNDLE"
