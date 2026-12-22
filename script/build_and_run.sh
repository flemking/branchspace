#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="BranchSpaceApp"
BUNDLE_ID="com.webxify.branchspace"
MIN_SYSTEM_VERSION="26.0"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=bundle_support.sh
source "$ROOT_DIR/script/bundle_support.sh"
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
BIN_DIR="$(swift build --show-bin-path)"
BUILD_BINARY="$BIN_DIR/$APP_NAME"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_MACOS"
mkdir -p "$APP_RESOURCES"
cp "$BUILD_BINARY" "$APP_BINARY"
cp "$ROOT_DIR/apps/macos/BranchSpaceApp/Info.plist" "$APP_CONTENTS/Info.plist"
cp "$ICON_PNG" "$APP_RESOURCES/BranchSpaceIcon.png"
cp -R "$ROOT_DIR/apps/macos/BranchSpaceApp/Resources/Fonts" "$APP_RESOURCES/Fonts"
iconutil -c icns "$ICONSET_DIR" -o "$APP_RESOURCES/BranchSpaceIcon.icns"
# The asset catalog carries AccentColor (NSAccentColorName), which the sidebar selection and controls follow.
xcrun actool "$ROOT_DIR/apps/macos/BranchSpaceApp/Resources/Assets.xcassets" --compile "$APP_RESOURCES" \
  --platform macosx --minimum-deployment-target "$MIN_SYSTEM_VERSION" \
  --output-partial-info-plist "$DIST_DIR/assetcatalog-info.plist" >/dev/null
chmod +x "$APP_BINARY"
embed_frameworks "$APP_BUNDLE" "$BIN_DIR" "$APP_NAME"

# Sign with the hardened runtime so this bundle matches what ships, and with a stable identity so
# macOS privacy grants (folder access) survive rebuilds instead of resetting every time.
SIGN_IDENTITY="${BRANCHSPACE_SIGN_IDENTITY:-}"
if [ -z "$SIGN_IDENTITY" ]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ { print $2; exit }')"
fi
if [ -z "$SIGN_IDENTITY" ]; then
  SIGN_IDENTITY="-"
  echo "warning: no Apple Development signing identity found (set BRANCHSPACE_SIGN_IDENTITY to override); signing ad-hoc, so macOS privacy grants will not persist across rebuilds." >&2
fi

if ! sign_bundle "$APP_BUNDLE" "$SIGN_IDENTITY" "$ROOT_DIR/apps/macos/BranchSpaceApp/BranchSpaceApp.entitlements" "$BUNDLE_ID"; then
  echo "error: codesign failed" >&2
  exit 1
fi

# DEBUG QA switches (see Support/ScanDebugOptions.swift) are forwarded to the app when set.
open_app() {
  local env_args=()
  for name in BRANCHSPACE_SCAN_DELAY_MS BRANCHSPACE_ROOT BRANCHSPACE_FORCE_ONBOARDING BRANCHSPACE_WINDOW_SIZE BRANCHSPACE_NO_CACHE BRANCHSPACE_EDITION BRANCHSPACE_PAYWALL BRANCHSPACE_UPDATES BRANCHSPACE_CLEANUP_DEMO; do
    if [ -n "${!name:-}" ]; then env_args+=(--env "$name=${!name}"); fi
  done
  /usr/bin/open -n ${env_args[@]+"${env_args[@]}"} "$APP_BUNDLE" ${BRANCHSPACE_APP_ARGS:+--args $BRANCHSPACE_APP_ARGS}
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
