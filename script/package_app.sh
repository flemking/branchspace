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

echo "Packaged $APP_BUNDLE"
