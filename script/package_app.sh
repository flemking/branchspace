#!/usr/bin/env bash
# Builds the release app bundle and, optionally, the DMG people download.
#   script/package_app.sh          dist/BranchSpace.app
#   script/package_app.sh --dmg    dist/BranchSpace.app and dist/BranchSpace.dmg
#
# Signing: with DEVELOPER_ID_APPLICATION set ("Developer ID Application: …"), the bundle is signed for
# distribution with the hardened runtime and a secure timestamp, ready for notarization. Without it, the
# bundle is signed ad-hoc: it runs, but Gatekeeper asks the user to approve it once (Open Anyway).
set -euo pipefail

PRODUCT="BranchSpaceApp"          # SwiftPM product and executable name
BUNDLE_NAME="BranchSpace"         # what people see in /Applications
BUNDLE_ID="com.webxify.branchspace"
MIN_SYSTEM_VERSION="26.0"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_SOURCES="$ROOT_DIR/apps/macos/BranchSpaceApp"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$BUNDLE_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_RESOURCES="$APP_CONTENTS/Resources"
MAKE_DMG=false
[ "${1:-}" = "--dmg" ] && MAKE_DMG=true

# Universal release binary: Apple silicon and Intel (macOS 26 still runs on both).
swift build -c release --product "$PRODUCT" --arch arm64 --arch x86_64
BUILD_BINARY="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$PRODUCT"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_CONTENTS/MacOS" "$APP_RESOURCES"
cp "$BUILD_BINARY" "$APP_CONTENTS/MacOS/$PRODUCT"
chmod +x "$APP_CONTENTS/MacOS/$PRODUCT"
cp "$APP_SOURCES/Info.plist" "$APP_CONTENTS/Info.plist"

# Resources: the icon, and the asset catalog carrying AccentColor.
cp "$APP_SOURCES/Resources/BranchSpaceIcon.png" "$APP_RESOURCES/BranchSpaceIcon.png"
iconutil -c icns "$APP_SOURCES/Resources/BranchSpaceIcon.iconset" -o "$APP_RESOURCES/BranchSpaceIcon.icns"
xcrun actool "$APP_SOURCES/Resources/Assets.xcassets" --compile "$APP_RESOURCES" \
  --platform macosx --minimum-deployment-target "$MIN_SYSTEM_VERSION" \
  --output-partial-info-plist "$DIST_DIR/assetcatalog-info.plist" >/dev/null

SIGN_ARGS=(--force --options runtime --entitlements "$APP_SOURCES/BranchSpaceApp.entitlements" --identifier "$BUNDLE_ID")
if [ -n "${DEVELOPER_ID_APPLICATION:-}" ]; then
  codesign "${SIGN_ARGS[@]}" --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$APP_BUNDLE"
  echo "Signed with $DEVELOPER_ID_APPLICATION"
else
  codesign "${SIGN_ARGS[@]}" --sign - "$APP_BUNDLE"
  echo "warning: DEVELOPER_ID_APPLICATION is not set; signed ad-hoc (Gatekeeper will ask users to approve it once)." >&2
fi
codesign --verify --deep --strict "$APP_BUNDLE"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_CONTENTS/Info.plist")"
echo "Packaged $APP_BUNDLE ($VERSION, $(lipo -archs "$APP_CONTENTS/MacOS/$PRODUCT"))"

if $MAKE_DMG; then
  DMG="$DIST_DIR/$BUNDLE_NAME.dmg"
  STAGING="$(mktemp -d)"
  trap 'rm -rf "$STAGING"' EXIT
  ditto "$APP_BUNDLE" "$STAGING/$BUNDLE_NAME.app"
  ln -s /Applications "$STAGING/Applications"
  rm -f "$DMG"
  hdiutil create -volname "$BUNDLE_NAME $VERSION" -srcfolder "$STAGING" -fs APFS -format ULFO -ov "$DMG" >/dev/null
  if [ -n "${DEVELOPER_ID_APPLICATION:-}" ]; then
    codesign --force --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$DMG"
  fi
  echo "Created $DMG ($(du -h "$DMG" | cut -f1))"
fi
