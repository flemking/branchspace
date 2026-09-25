#!/usr/bin/env bash
# Builds the landing site and deploys it to Cloudflare (branchspace.flemking.com) with the release DMG and the
# Sparkle update feed. The repository is private, so downloads and updates are served from the site, not GitHub.
#   script/deploy_site.sh [path/to/BranchSpace.dmg]     (default: dist/BranchSpace.dmg; DRY_RUN=1 builds without deploying)
#
# Publishes:
#   /download/BranchSpace.dmg                       what the site's Download buttons fetch
#   /download/BranchSpace-<version>-<build>.dmg     the same file under a unique name, for updates (never cached stale)
#   /download/BranchSpace.dmg.sha256
#   /appcast.xml                                    Sparkle's feed, signed with the EdDSA key in your login Keychain
# Then pings IndexNow with the pages whose text changed (script/indexnow.py).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DMG="${1:-$ROOT_DIR/dist/BranchSpace.dmg}"
SIGN_UPDATE="$ROOT_DIR/.build/artifacts/sparkle/Sparkle/bin/sign_update"
ORIGIN="https://branchspace.flemking.com"
[ -f "$DMG" ] || { echo "error: no DMG at $DMG (run script/package_app.sh --dmg first)" >&2; exit 1; }

# Read the version and build from the app inside the DMG, so the feed always describes the file it points to.
MOUNT="$(mktemp -d)"
hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT" "$DMG" >/dev/null
PLIST="$MOUNT/BranchSpace.app/Contents/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
MINIMUM="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$PLIST")"
hdiutil detach -quiet "$MOUNT"

cd "$ROOT_DIR/landing"
npm run build
mkdir -p out/download
cp "$DMG" out/download/BranchSpace.dmg
VERSIONED="BranchSpace-$VERSION-$BUILD.dmg"
cp "$DMG" "out/download/$VERSIONED"
(cd out/download && shasum -a 256 BranchSpace.dmg > BranchSpace.dmg.sha256)

if [ -x "$SIGN_UPDATE" ]; then
  # sign_update prints: sparkle:edSignature="…" length="…"
  SIGNATURE_ATTRIBUTES="$("$SIGN_UPDATE" --account branchspace "out/download/$VERSIONED")"
  NOTES="$(python3 - "$ROOT_DIR/CHANGELOG.md" "$VERSION" <<'PY'
import html, re, sys
path, version = sys.argv[1], sys.argv[2]
lines, capture = [], False
for line in open(path, encoding="utf-8"):
    if line.startswith("## "):
        if capture: break
        capture = line.strip() == f"## {version}"
        continue
    if capture: lines.append(line.rstrip())
def inline(text):
    text = html.escape(text)
    return re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", re.sub(r"`(.+?)`", r"<code>\1</code>", text))
out, in_list = [], False
for line in lines:
    if line.startswith("- "):
        if not in_list: out.append("<ul>"); in_list = True
        out.append(f"<li>{inline(line[2:])}</li>")
    else:
        if in_list: out.append("</ul>"); in_list = False
        if line.strip(): out.append(f"<p>{inline(line)}</p>")
if in_list: out.append("</ul>")
print("\n".join(out))
PY
)"
  cat > out/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>BranchSpace</title>
    <link>$ORIGIN/appcast.xml</link>
    <language>en</language>
    <item>
      <title>BranchSpace $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MINIMUM</sparkle:minimumSystemVersion>
      <description><![CDATA[
$NOTES
      ]]></description>
      <enclosure url="$ORIGIN/download/$VERSIONED" type="application/x-apple-diskimage" $SIGNATURE_ATTRIBUTES />
    </item>
  </channel>
</rss>
XML
  echo "Appcast: BranchSpace $VERSION (build $BUILD)"
else
  echo "warning: $SIGN_UPDATE not found (run swift package resolve); deploying without an update feed." >&2
fi

[ "${DRY_RUN:-}" = 1 ] && { echo "Dry run: built out/ without deploying."; exit 0; }
echo "Deploying with $(cut -d' ' -f1 out/download/BranchSpace.dmg.sha256)"
npx -y wrangler@4 deploy

# Tell search engines which pages changed (IndexNow). Never fails the deploy.
python3 "$ROOT_DIR/script/indexnow.py" out || true
