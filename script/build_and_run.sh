#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="BranchSpaceApp"
BUNDLE_ID="com.webxify.branchspace"
MIN_SYSTEM_VERSION="14.0"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_BINARY="$APP_MACOS/$APP_NAME"
ICONSET_DIR="$ROOT_DIR/apps/macos/BranchSpaceApp/Resources/BranchSpaceIcon.iconset"
ICON_PNG="$ROOT_DIR/apps/macos/BranchSpaceApp/Resources/BranchSpaceIcon.png"

pkill -x "$APP_NAME" >/dev/null 2>&1 || true

swift build --product "$APP_NAME"
BUILD_BINARY="$(swift build --show-bin-path)/$APP_NAME"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_MACOS"
mkdir -p "$APP_RESOURCES"
cp "$BUILD_BINARY" "$APP_BINARY"
cp "$ROOT_DIR/apps/macos/BranchSpaceApp/Info.plist" "$APP_CONTENTS/Info.plist"
cp "$ICON_PNG" "$APP_RESOURCES/BranchSpaceIcon.png"
iconutil -c icns "$ICONSET_DIR" -o "$APP_RESOURCES/BranchSpaceIcon.icns"
chmod +x "$APP_BINARY"

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 1
    pgrep -x "$APP_NAME" >/dev/null
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
