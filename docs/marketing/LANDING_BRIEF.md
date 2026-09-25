# BranchSpace landing page — brief

The next build: a landing page with the same Apple-grade finish as the app, whose one job is to get the right
developers to **Download for Mac**. Everything below is grounded in a real scan, sourced research, or the real app.

## 1. Positioning

**Not a Mac cleaner. Lifecycle management for the worktrees your AI agents leave behind.**

- **Hibernate, don't delete.** BranchSpace only ever moves *rebuildable* data (dependencies, build output, caches) out
  of worktrees you're not using — never source, Git history, lockfiles or uncommitted work.
- **Review first, Put Back anytime.** Every cleanup is a reviewed plan with a receipt; everything goes to the Trash, and
  ⌘Z puts it back.
- **Local only.** Nothing leaves the Mac.

**Audience:** developers on Macs (often 256–512 GB) who run AI coding agents — Claude Code, Cursor, Codex, Conductor —
or juggle many worktrees and JavaScript monorepos. Their scene: a "disk almost full" warning mid-build.

## 2. Proof we can use

### Measured (real, on the founder's Mac — label it that way)
One read-only scan of a home folder, September 2026, 3 minutes:

| | |
|---|---|
| Repositories | 90 |
| Checkouts measured | 130 |
| Measured | 75.2 GB |
| **Rebuildable** | **27.6 GB (37%)** — 25.4 GB dependencies, 2.0 GB caches |
| In dormant worktrees | 13.5 GB across 21 worktrees |
| Largest single worktree | 2.9 GB rebuildable |
| Disk before | 97% full (17 GB free) |

Suggested line: *"On my own Mac, BranchSpace found 27.6 GB I could rebuild any time — 37% of every project I have."*

### Sourced (quote exactly, link the source)
- A Cursor user: 22+ agent worktrees ≈ **140 GB in one week** — [Cursor forum](https://forum.cursor.com/t/windows-request-to-disable-automatic-worktree-creation-critical-disk-space-issue/146189)
- **76 worktrees × 1.3 GB of node_modules** filled a disk to 100% — [station#516](https://github.com/kontourai/station/issues/516)
- An agent's auto-cleanup **deleted 10 days of uncommitted work** — [claude-code#46444](https://github.com/anthropics/claude-code/issues/46444)
- **One Next.js cache: 18.9 GiB** — [Claire Vo](https://clairevo.com/ai-workflows/clean-up-development-caches)
- Agents' cleanup silently doesn't run; squash-merged PRs leave ~25 worktrees / ~13 GB — [claude-code#92061](https://github.com/anthropics/claude-code/issues/92061)

Never invent numbers. Vendor blogs' "average GB" figures are advertising — don't cite them.

## 3. Page structure (top to bottom)

| # | Section | Message | Visual | Motion |
|---|---|---|---|---|
| 1 | **Hero** | "Your agents clone. Your disk pays." / sub: "BranchSpace hibernates the worktrees you're not using and gives the space back — safely, reversibly, on your Mac." CTA **Download for Mac** (macOS 26) + "See how it works" | `dark/02-overview.png` floating on a glass stage | Window rises and settles; donut sweeps to 62%; 30,8 GB counts up; gentle pointer tilt (like the app's stats) |
| 2 | **The problem** | Three sourced numbers as big counters | Counters (140 GB / 76 × 1.3 GB / 18.9 GiB) with source links | Numbers roll when scrolled into view |
| 3 | **How it works** (sticky, 4 steps) | Scan → Review → Reclaim → Put Back | `01-scanning` → `04-review` → `05-reclaimed` → `06-activity` | Pinned window swaps screens as you scroll; the toolbar pill morphs; the toast springs in |
| 4 | **Trust** | The four questions every cleanup answers; "Your work is never touched" | `03-worktrees-inspector` (uncommitted-changes safety line highlighted) | Each question lights up in sequence |
| 5 | **Built for agents** | Branch names like `claude/…`, `cursor/…`, `codex/…` are first-class | Crop of the Worktrees table | Rows stream in |
| 6 | **Real numbers** | The founder's scan table | Stat tiles in glass | Counters |
| 7 | **Why not…** | vs npkill, CleanMyMac, deleting by hand, agents' own cleanup | Comparison table (from the research) | — |
| 8 | **Pricing** | Basic free; Pro one-time (only claim what ships) | Existing pricing content | — |
| 9 | **FAQ** | What counts as rebuildable? How do I restore? Does it touch Git? What leaves my Mac? | Accordion | — |
| 10 | **Final CTA** | "Get your space back." | Onboarding shot `00-onboarding` | — |

Light mode uses the `light/` set; the page follows the visitor's appearance.

## 4. Design system (mirror the app)
- Accent `#5B45D6` (light) / `#9C8CFF` (dark); state colors from `apps/macos/DESIGN.md`.
- Type: system stack; figures and headlines in SF Pro Rounded (`font-family: ui-rounded, …`), body in SF Pro.
- Glass: `backdrop-filter` cards with a faint accent tint and a pointer-follow highlight — used for stats and the hero
  stage only, as in the app.
- Motion: the existing `motion` dependency; every effect has a `prefers-reduced-motion` fallback.
- Screenshots: the real app on an **illustrative demo workspace** (see below) — caption them "Illustrative workspace".

## 5. Assets
- `docs/marketing/screenshots/dark/` — 00 onboarding, 01 scanning, 02 overview, 03 worktrees + inspector, 04 review,
  05 reclaimed, 06 activity, 07 settings (2704×1824 @2x, transparent window shadow).
- `docs/marketing/screenshots/light/` — 00, 02, 03, 04, 07.
- Regenerate any shot: `script/make_demo_workspace.sh`, then run the app with `BRANCHSPACE_ROOT=~/Developer
  BRANCHSPACE_WINDOW_SIZE=1240x800` (add `BRANCHSPACE_APP_ARGS="-BranchSpace.appearance light"` for light) and capture
  with `screencapture -l <window-id>`. Remove the demo with `script/make_demo_workspace.sh --remove`.
- Still to make: a 20-second screen recording of Scan → Clean Up → Put Back for the hero or the how-it-works section.

## 6. SEO targets
"git worktree disk space", "node_modules taking up space mac", "claude code worktrees disk full", "cursor worktrees
disk space", "clean node_modules safely", "mac developer disk cleanup". Each FAQ answer and guide should target one.

## 7. Guardrails
- Only claim what ships today; mark Pro features as coming.
- Numbers come from the real scan or linked sources, never estimates.
- Screenshots from the demo workspace are labeled illustrative.
