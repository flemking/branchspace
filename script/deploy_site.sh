#!/usr/bin/env bash
# Builds the landing site and deploys it to Cloudflare (branchspace.flemking.com) with the current DMG at
# /download/BranchSpace.dmg. The repository is private, so downloads are served from the site, not GitHub.
#   script/deploy_site.sh [path/to/BranchSpace.dmg]     (default: dist/BranchSpace.dmg)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DMG="${1:-$ROOT_DIR/dist/BranchSpace.dmg}"
[ -f "$DMG" ] || { echo "error: no DMG at $DMG (run script/package_app.sh --dmg first)" >&2; exit 1; }

cd "$ROOT_DIR/landing"
npm run build
mkdir -p out/download
cp "$DMG" out/download/BranchSpace.dmg
(cd out/download && shasum -a 256 BranchSpace.dmg > BranchSpace.dmg.sha256)
echo "Deploying with $(cut -d' ' -f1 out/download/BranchSpace.dmg.sha256)"
npx -y wrangler@4 deploy
