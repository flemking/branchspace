#!/usr/bin/env bash
# Shared by build_and_run.sh (development) and package_app.sh (release): embeds the frameworks the app links
# (Sparkle) into the bundle, and signs the bundle inside-out. Source it; don't run it.

# embed_frameworks <app bundle> <SwiftPM bin path> <executable name>
embed_frameworks() {
  local bundle="$1" bin="$2" executable="$3"
  local frameworks="$bundle/Contents/Frameworks"
  local binary="$bundle/Contents/MacOS/$executable"
  mkdir -p "$frameworks"
  rm -rf "$frameworks/Sparkle.framework"
  ditto "$bin/Sparkle.framework" "$frameworks/Sparkle.framework"
  # Load frameworks from Contents/Frameworks, and drop the build machine's absolute search paths.
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$binary" 2>/dev/null || true
  otool -l "$binary" | awk '/LC_RPATH/ { getline; getline; print $2 }' | while read -r path; do
    case "$path" in
      /*) install_name_tool -delete_rpath "$path" "$binary" ;;
    esac
  done
}

# sign_bundle <app bundle> <identity, or - for ad-hoc> <entitlements> <bundle id> [extra codesign flags…]
# Nested code first (Sparkle's helpers, then the framework), the app last. With a real identity everything gets the
# hardened runtime (notarization needs it). Ad-hoc builds go without: an ad-hoc process has no Team ID, and under the
# hardened runtime dyld refuses to load any framework that isn't part of its own signature.
sign_bundle() {
  local bundle="$1" identity="$2" entitlements="$3" identifier="$4"
  shift 4
  local flags=(--force --sign "$identity" "$@")
  [ "$identity" != "-" ] && flags+=(--options runtime)
  local sparkle="$bundle/Contents/Frameworks/Sparkle.framework"
  if [ -d "$sparkle" ]; then
    local version="$sparkle/Versions/B"
    for item in "$version"/XPCServices/*.xpc "$version/Autoupdate" "$version/Updater.app"; do
      [ -e "$item" ] && codesign "${flags[@]}" "$item"
    done
    codesign "${flags[@]}" "$sparkle"
  fi
  codesign "${flags[@]}" --entitlements "$entitlements" --identifier "$identifier" "$bundle"
}
