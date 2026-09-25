#!/usr/bin/env bash
# Builds a throwaway workspace of Git repositories and worktrees for UI QA.
#   script/make_fixture_workspace.sh [dir] [count]
# Defaults: $TMPDIR/bs-fixture, 150 repositories. Every third repository also gets a linked worktree, and
# each project carries a package.json, a lockfile and small node_modules/dist folders so there is something
# to measure and review. Point the app at it with BRANCHSPACE_ROOT=<dir> ./script/build_and_run.sh.
set -euo pipefail

DIR="${1:-${TMPDIR:-/tmp}/bs-fixture}"
COUNT="${2:-150}"
MANAGERS=(npm pnpm yarn bun)
LOCKFILES=(package-lock.json pnpm-lock.yaml yarn.lock bun.lockb)

rm -rf "$DIR"
mkdir -p "$DIR"

populate() {
  local project="$1" index="$2" manager_index=$(( $2 % 4 ))
  printf '{ "name": "fixture-%s", "version": "1.0.0" }\n' "$index" > "$project/package.json"
  echo "lock" > "$project/${LOCKFILES[$manager_index]}"
  mkdir -p "$project/node_modules/pkg-a" "$project/node_modules/pkg-b" "$project/dist"
  local files=$(( (index % 7 + 1) * 6 ))
  for i in $(seq 1 "$files"); do
    head -c $(( 4096 * (index % 5 + 1) )) /dev/zero > "$project/node_modules/pkg-a/file$i.js"
  done
  head -c 65536 /dev/zero > "$project/dist/bundle.js"
}

for n in $(seq 1 "$COUNT"); do
  repo="$DIR/project-$(printf '%03d' "$n")"
  mkdir -p "$repo/src"
  git -C "$repo" init -q -b main
  echo "console.log($n)" > "$repo/src/index.js"
  printf 'node_modules\ndist\n' > "$repo/.gitignore"
  populate "$repo" "$n"
  git -C "$repo" add -A >/dev/null
  git -C "$repo" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm "init"
  if (( n % 5 == 0 )); then echo "// uncommitted" >> "$repo/src/index.js"; fi
  if (( n % 3 == 0 )); then
    wt="$DIR/project-$(printf '%03d' "$n")-feature"
    git -C "$repo" worktree add -q -b "feature/fixture-branch-with-a-long-name-$n" "$wt"
    populate "$wt" "$(( n + 1 ))"
  fi
  # Spread source activity across the last year so Active, Recent and Dormant all appear. Activity is the newest
  # source file, so every file outside the generated folders is backdated.
  age_days=$(( (n * 37) % 365 ))
  stamp="$(date -v-"${age_days}"d +%Y%m%d%H%M)"
  for project in "$repo" "${wt:-}"; do
    [ -n "$project" ] && [ -d "$project" ] || continue
    find "$project" -type f -not -path "*/node_modules/*" -not -path "*/dist/*" -not -path "*/.git/*" -exec touch -t "$stamp" {} +
  done
  unset wt
done

echo "Fixture ready: $DIR ($COUNT repositories)"
