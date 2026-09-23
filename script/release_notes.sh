#!/usr/bin/env bash
# Prints release notes for a version: the CHANGELOG section, how to install, and, for builds that aren't
# notarized yet, the one-time Open Anyway step.
#   script/release_notes.sh <version> <notarized: 0|1>
set -euo pipefail

VERSION="$1"
NOTARIZED="${2:-0}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# The "## <version>" section of the changelog, without its heading.
awk -v v="## $VERSION" '$0 == v { found = 1; next } found && /^## / { exit } found { print }' "$ROOT_DIR/CHANGELOG.md"

cat <<'NOTES'

## Install

1. Download **BranchSpace.dmg** below and open it.
2. Drag **BranchSpace** into **Applications**.
3. Open BranchSpace and choose the folders that hold your projects.

Requires macOS 26 or later, on Apple silicon or Intel. Nothing leaves your Mac.
NOTES

if [ "$NOTARIZED" != "1" ]; then
  cat <<'NOTES'

### First launch

This early build isn't notarized by Apple yet, so macOS asks you to approve it once:

1. Open BranchSpace. macOS says it can't verify the app — click **Done**.
2. Open **System Settings → Privacy & Security**, scroll to **Security**, and click **Open Anyway** next to BranchSpace.
3. Confirm with your password or Touch ID. From then on it opens normally.

The full source is in this repository; verify the download with `BranchSpace.dmg.sha256`.
NOTES
fi
