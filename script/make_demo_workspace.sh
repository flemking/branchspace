#!/usr/bin/env bash
# Builds a believable demo workspace for marketing screenshots:
#   script/make_demo_workspace.sh [dir]          (default: ~/Developer)
#   script/make_demo_workspace.sh --remove [dir]
#
# Realistic repositories, agent worktrees (claude/…, cursor/…, codex/…), package managers, ages and uncommitted
# changes. Generated folders are filled with APFS clones of two small blobs, so each project reports realistic sizes
# (hundreds of MB of node_modules) while the whole demo occupies only ~100 MB on disk. Everything here is synthetic;
# label screenshots taken from it as illustrative.
set -euo pipefail

MARKER=".branchspace-demo"
if [ "${1:-}" = "--remove" ]; then
  DIR="${2:-$HOME/Developer}"
  [ -f "$DIR/$MARKER" ] || { echo "refusing: $DIR is not a BranchSpace demo workspace" >&2; exit 1; }
  rm -rf "$DIR"
  echo "Removed $DIR"
  exit 0
fi

DIR="${1:-$HOME/Developer}"
if [ -e "$DIR" ] && [ ! -f "$DIR/$MARKER" ]; then
  echo "refusing: $DIR exists and is not a BranchSpace demo workspace" >&2
  exit 1
fi
rm -rf "$DIR"
mkdir -p "$DIR/.blobs"
touch "$DIR/$MARKER"

# Two 48 MB blobs; every generated file is a copy-on-write clone of one of them.
dd if=/dev/urandom of="$DIR/.blobs/a.bin" bs=1m count=48 status=none
dd if=/dev/urandom of="$DIR/.blobs/b.bin" bs=1m count=48 status=none
BLOB_COUNT=0

# fill <folder> <megabytes>: clones blobs into the folder until it reports roughly that size.
fill() {
  local folder="$1" megabytes="$2" i=0
  mkdir -p "$folder"
  while (( megabytes > 0 )); do
    local blob="a"; (( (BLOB_COUNT + i) % 2 )) && blob="b"
    cp -c "$DIR/.blobs/$blob.bin" "$folder/chunk-$i.bin"
    megabytes=$(( megabytes - 48 )); i=$(( i + 1 ))
  done
  BLOB_COUNT=$(( BLOB_COUNT + i ))
}

# stamp <project> <days ago>: backdates every source file (activity is the newest source file).
stamp() {
  local project="$1" days="$2"
  local when; when="$(date -v-"${days}"d +%Y%m%d%H%M)"
  find "$project" -type f -not -path "*/node_modules/*" -not -path "*/.next/*" -not -path "*/dist/*" \
    -not -path "*/.turbo/*" -not -path "*/.git/*" -exec touch -t "$when" {} +
}

lockfile() {
  case "$1" in
    npm) echo "package-lock.json" ;; pnpm) echo "pnpm-lock.yaml" ;; yarn) echo "yarn.lock" ;; bun) echo "bun.lock" ;;
  esac
}

# project <path> <manager> <node_modules MB> <build folder> <build MB>
populate() {
  local path="$1" manager="$2" deps="$3" build="$4" buildmb="$5"
  mkdir -p "$path/src"
  # A linked worktree already has these from its checkout; rewriting them would make every worktree look dirty.
  [ -f "$path/package.json" ] || printf '{ "name": "%s", "private": true }\n' "$(basename "$path")" > "$path/package.json"
  [ -f "$path/$(lockfile "$manager")" ] || echo "# lock" > "$path/$(lockfile "$manager")"
  [ -f "$path/.gitignore" ] || printf 'node_modules\n.next\ndist\n.turbo\nassets\n' > "$path/.gitignore"
  [ -f "$path/src/index.ts" ] || echo "export const app = '$(basename "$path")'" > "$path/src/index.ts"
  # Source, assets and Git data a real project keeps: roughly as heavy as its dependencies, never rebuildable.
  fill "$path/assets" $(( deps * 3 / 4 ))
  fill "$path/node_modules/.store" "$deps"
  [ "$build" != "-" ] && fill "$path/$build" "$buildmb"
  return 0
}

commit() {
  git -C "$1" add -A >/dev/null
  git -C "$1" -c user.name="Demo" -c user.email="demo@example.invalid" commit -qm "${2:-Initial commit}"
}

# repo <name> <manager> <deps MB> <build> <build MB> <days>
repo() {
  local name="$1" manager="$2" deps="$3" build="$4" buildmb="$5" days="$6"
  local path="$DIR/$name"
  mkdir -p "$path"
  git -C "$path" init -q -b main
  populate "$path" "$manager" "$deps" "$build" "$buildmb"
  commit "$path"
  stamp "$path" "$days"
}

# worktree <repo> <branch> <deps MB> <build> <build MB> <days> [dirty]
worktree() {
  local name="$1" branch="$2" deps="$3" build="$4" buildmb="$5" days="$6" dirty="${7:-}"
  local repo="$DIR/$name"
  local slug="${branch//\//-}"
  local path="$DIR/.worktrees/$name/$slug"
  mkdir -p "$(dirname "$path")"
  git -C "$repo" worktree add -q -b "$branch" "$path"
  local manager
  for m in npm pnpm yarn bun; do [ -f "$repo/$(lockfile "$m")" ] && manager="$m"; done
  populate "$path" "$manager" "$deps" "$build" "$buildmb"
  [ -n "$dirty" ] && echo "// work in progress" >> "$path/src/index.ts"
  stamp "$path" "$days"
}

#          name                 pm    deps  build   MB   days
repo       storefront           pnpm  1320  .next   640  1
worktree   storefront claude/checkout-redesign   1290 .next 610 48
worktree   storefront claude/fix-cart-race       1270 .next 580 61 dirty
worktree   storefront cursor/tailwind-v4-upgrade 1310 .next 600 37
worktree   storefront codex/i18n-date-formats    1250 .next 560 92
worktree   storefront feature/apple-pay          1300 .next 620 3

repo       api-gateway          npm   860   dist    70   2
worktree   api-gateway codex/openapi-types       840  dist 60 55
worktree   api-gateway feature/rate-limits       850  dist 70 120 dirty
worktree   api-gateway claude/pagination-cursor  830  dist 60 74

repo       design-system        yarn  1080  dist    120  9
worktree   design-system cursor/button-tokens    1040 dist 110 66
worktree   design-system release/2.4             1060 dist 120 140

repo       analytics-dashboard  npm   940   dist    90   14
worktree   analytics-dashboard claude/chart-perf 920 dist 80 45
worktree   analytics-dashboard claude/export-csv 910 dist 80 52

repo       mobile-app           bun   1450  -       0    4
worktree   mobile-app feature/offline-sync       1420 - 0 88 dirty

repo       billing-service      npm   720   dist    40   31
worktree   billing-service hotfix/stripe-webhooks 700 dist 40 170

repo       docs-site            pnpm  610   dist    150  75
repo       marketing-site       pnpm  980   .next   420  21
repo       cli-tools            bun   260   dist    30   210

# Local projects (no Git).
for spec in "playground:npm:540:dist:30:130" "hackathon-2025:pnpm:1120:.next:380:260"; do
  IFS=: read -r name manager deps build buildmb days <<< "$spec"
  populate "$DIR/$name" "$manager" "$deps" "$build" "$buildmb"
  stamp "$DIR/$name" "$days"
done

echo "Demo workspace ready: $DIR ($(du -sh "$DIR" | cut -f1) on disk)"
