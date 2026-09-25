#!/usr/bin/env bash
# Builds, signs, notarizes and publishes a release from this Mac — no CI minutes needed.
#   script/release.sh <version>        e.g. script/release.sh 1.0.1
#
# Before running: bump CFBundleShortVersionString in Info.plist, add a "## <version>" section to CHANGELOG.md, and
# commit. The script then:
#   1. checks the version, changelog and a clean tree, and runs the full test suite;
#   2. builds the universal DMG signed with the Developer ID (hardened runtime, secure timestamp);
#   3. notarizes it with the `branchspace` notarytool profile, staples the ticket and checks it with Gatekeeper;
#   4. tags v<version>, pushes, deploys the site with the DMG and signed appcast, and creates the GitHub release.
# Nothing is published unless notarization succeeds.
set -euo pipefail

VERSION="${1:?usage: script/release.sh <version>}"
TAG="v$VERSION"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IDENTITY="${DEVELOPER_ID_APPLICATION:-Developer ID Application: Babatounde Bohiki (A3LPUVNR8D)}"
PROFILE="${NOTARY_PROFILE:-branchspace}"
DMG="$ROOT_DIR/dist/BranchSpace.dmg"
cd "$ROOT_DIR"

step() { printf '\n==> %s\n' "$*"; }
fail() { echo "error: $*" >&2; exit 1; }

step "Checking $TAG"
PLIST_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' apps/macos/BranchSpaceApp/Info.plist)"
[ "$PLIST_VERSION" = "$VERSION" ] || fail "Info.plist says $PLIST_VERSION, not $VERSION"
grep -q "^## $VERSION\$" CHANGELOG.md || fail "CHANGELOG.md has no '## $VERSION' section"
[ -z "$(git status --porcelain --untracked-files=no)" ] || fail "commit your changes first"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && fail "$TAG already exists"
security find-identity -v -p codesigning | grep -qF "$IDENTITY" || fail "signing identity not in the keychain: $IDENTITY"
xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null || fail "notarytool profile '$PROFILE' doesn't work"

step "Testing"
TEST_LOG="$(mktemp)"
if ! swift test >"$TEST_LOG" 2>&1; then
  grep -E "✘|error:" "$TEST_LOG" | head -20
  fail "tests failed (full log: $TEST_LOG)"
fi
grep -E "Test run with" "$TEST_LOG"
rm -f "$TEST_LOG"

step "Building and signing"
DEVELOPER_ID_APPLICATION="$IDENTITY" ./script/package_app.sh --dmg

step "Notarizing (a first submission can take a while; later ones take minutes)"
SUBMISSION="$(xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --output-format json | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')"
echo "submission $SUBMISSION"
while :; do
  # Poll instead of --wait: a dropped connection only costs one poll, not the whole wait.
  STATUS="$(xcrun notarytool info "$SUBMISSION" --keychain-profile "$PROFILE" --output-format json 2>/dev/null \
    | python3 -c 'import json,sys; print(json.load(sys.stdin).get("status",""))' 2>/dev/null || true)"
  case "$STATUS" in
    Accepted) echo "accepted"; break ;;
    Invalid|Rejected)
      xcrun notarytool log "$SUBMISSION" --keychain-profile "$PROFILE" || true
      fail "notarization $STATUS — nothing was published" ;;
    *) sleep 30 ;;
  esac
done
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
spctl -a -t open --context context:primary-signature -vv "$DMG"

step "Publishing $TAG"
git tag -a "$TAG" -m "BranchSpace $VERSION"
git push
git push origin "$TAG"
./script/deploy_site.sh "$DMG"
NOTES="$(mktemp)"
./script/release_notes.sh "$VERSION" 1 > "$NOTES"
(cd dist && shasum -a 256 BranchSpace.dmg > BranchSpace.dmg.sha256)
gh release create "$TAG" "$DMG" "$DMG.sha256" --title "BranchSpace $VERSION" --notes-file "$NOTES" --latest
rm -f "$NOTES"

step "Released BranchSpace $VERSION"
curl -s https://branchspace.flemking.com/appcast.xml | grep -o "sparkle:shortVersionString>[^<]*" | head -1
