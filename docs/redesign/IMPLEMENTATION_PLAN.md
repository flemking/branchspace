# BranchSpace redesign v2 — implementation plan

Branch: `redesign-v2` (cut from `feat/1.2-trash-cleaning` + its uncommitted My Mac / Apps work, committed as the
baseline in `457be5a`).

## Inputs and what was missing

- `docs/redesign/REDESIGN_SPEC.md` **does not exist** in the repo, on this Mac, or in the design artifact. The
  mockups and the designer's notes were found in the claude.ai Design artifact "BranchSpace App Redesign" and copied
  to `docs/redesign/mockups/`. In place of the spec, this plan uses: the brief in the task, the canvas notes in
  `mockups/canvas.json`, the markup and `text/x-dc` scripts of each board, and `apps/macos/DESIGN.md`.
- Tokens were therefore read from the mockups (see "Design tokens" below), not from a spec table.

## Stack (what exists)

- Native macOS 26 app, Swift 6.2, SwiftUI, SwiftPM only (no Xcode project needed). `Package.swift` at the root.
- App target `apps/macos/BranchSpaceApp`: `App/` (entry `BranchSpaceApp.swift`, menu bar extra, commands),
  `Stores/` (`AppModel` is the single `@Observable` root; controllers per area), `Views/<Section>/`,
  `Views/DesignSystem/` (`BSTokens`, `BSComponents`, `BSGlass`).
- Engines in `packages/`: scanner-core (projects/worktrees), git-engine, storage-engine, safety-engine
  (`CleanupExecutor`, Trash + Put Back, in-use detection), devdata-engine (catalog, cleaner, Docker inventory,
  `DiskMap`, `AppInventory`), persistence (SQLite `history.sqlite`, schema V5), pro-services.
- Build `swift build --product BranchSpaceApp`; run `script/build_and_run.sh`; test `swift test` (158 tests green at
  baseline).

## Screen mapping

| v2 board | Existing code | Work |
|---|---|---|
| Sidebar (shared) | `Views/Shell/SidebarView.swift`, `NavigationItem` | Restyle: groups (— / Clean up / History), add **Smart Care**, merge Overview+Worktrees into **Projects**, badges, free-space footer + "Local only — nothing leaves this Mac". Locations move under Projects' "Add Folder…". |
| `MainV2` My Mac | `Views/MyMac/MyMacView.swift` (v1 layout), `DiskBreakdown`, `MacCleanupPlanner` | Rebuild: interactive ring + chips + side card per kind, Free-space chart (history + forecast + cleanup dots + warning line), three cards (Safe / Worth a look / Apps). Smart Care status pill in header. |
| `Cleaning` + `CleanDone` | `ReliefController` + `Views/Relief/ReliefSheet.swift` (step runner, skipped-with-reason) | Restyle running state (ring, step list); new Done state: before/after bar, removed per category (expandable), skipped + reason + retry, note, "Receipt saved in Activity", "Turn on Autopilot". Wire a receipt per run. |
| `DevDataV2` Developer Data | `Views/DeveloperData/DeveloperDataView.swift`, `DeveloperDataController`, `DevDataGrowth` | New Map (treemap by category, click to select, striped = your data shown only) + List toggle (existing list restyled). Stats: on disk, can be cleaned, grew this week. Sticky action bar "Clean N GB". |
| `ProjectsV2` Projects | `Views/Overview/OverviewView.swift` + `Views/Worktrees/WorktreesView.swift` | Merge into one page: summary strip (Idle / Working on / Not scanned), Map = bubble plot (size vs. last change, idle zone 45+ days, idle preselected) + List (existing Worktrees table). Sticky bar → existing review/cleanup flow. |
| `DockerV2` Docker | `Views/Docker/DockerView.swift`, `DockerController` | One bar (in use / safe / check first), build-cache chart (history), three lanes; only Safe preselected, volumes never preselected + warning. |
| `AppsV2` Apps | `Views/Apps/AppsView.swift`, `MacOverviewController` | Recency bar (segments clickable = filter), rows split app vs data, leftovers, installers, inspector with 12-week launch history. Sticky "Move to Trash". |
| `SmartCare` | none (pieces: `DiskWatcher`, `AutoPruner`, `AppSettings.smartScan/cleanupReminders/autoPrunes`, receipts) | New page: status card, Recovered this month, Disk % + forecast, Recovered per week chart, Autopilot rules (toggles), Noticed feed. |
| `MenuBarV2` | `Views/MenuBar/MenuBarContent.swift` | Restyle: live ring, Ready/After/forecast, 7-day sparkline, Clean Up button, quick actions, latest insight, Autopilot line. |
| v1 boards | — | List-view fallbacks and copy reference only. |
| Activity | `Views/Activity/ActivityView.swift` | Kept (History group). Light restyle via shared tokens only. |

## New data (Phase 3) vs. what exists

| Needed | Exists? | Plan |
|---|---|---|
| Daily free-space samples + forecast | `DiskWatcher` keeps in-memory samples + `BurnRate`; nothing persisted | Persistence V6 `daily_samples(series, key, day, value)` — one table for every daily series, pruned to 90 days. Series `free`. Forecast = least-squares slope over the last 14 days → days to 0. |
| Project last-change + state | `ProjectRecord.lastSourceActivity` + `state` | Exists. Use as is. |
| Per-app usage history | `InstalledApp.lastUsed` (Spotlight) once | Series `app-used`, key = app path, value = last-used day; "days opened" = distinct days seen in 12 weeks. |
| Docker build-cache history | `DockerInventory.buildCache` once | Series `docker-cache`, one sample per day. |
| Cleanup receipts store | `cleanup_receipts` + `cleanup_results` (V3); Dev Data runs already write them | Reuse. Clean Up runs add a summary receipt per run (projectID `cleanup:<uuid>`). |
| Smart Care scheduler | Smart Scan loop (`startSmartScan`), `AutoPruner`, reminders | Add `weeklySafeClean` setting + a check on each Smart Scan: if ≥ 7 days since last autopilot run, run only `AutoPruner`-eligible tool prunes (no project folders, no apps, no Docker volumes). |

## Design tokens (from the mockups)

- Accent `#8B7BF5` (buttons) / `#9C8CFF` (icons, links, selection); maps onto the existing `BSColor.accent`.
- Category colors (Apple system colors, so light mode works): builds `#9C8CFF` accent, dev tools purple `#BF5AF2`,
  apps blue `#0A84FF`, app data teal `#5AC8FA`, documents orange `#FF9F0A`, media pink `#FF375F`, Homebrew brown
  `#AC8E68`, macOS gray `#8E8E93`, free green `#30D158`, Docker indigo `#5E5CE6`, AI cyan `#63E6E2`, danger `#FF453A`.
- Surfaces: page `#161618` with a soft accent radial glow at the top; card = white 5 % fill + white 7 % border;
  radii 24 (hero card), 20 (cards), 14 (lists), 8–11 (icon tiles), capsules for buttons/chips.
- Type: Lexend 300–700 (bundled; registered at launch; falls back to SF if missing). Scale: 40/34 hero figures,
  17 section, 15 page title, 13 body, 12 meta, 11 caption.
- Secondary text `rgba(235,235,245,0.6)` → `.secondary`.

## Safety (non-negotiable, applied everywhere)

- Development never deletes outside a temp fixture dir; no clean commands against the real home, Docker or Xcode.
- Only the safe class is preselected. Project folders, apps, leftovers → Trash (Put Back). Caches → each tool's own
  prune. Docker volumes are never preselected and carry a warning.
- In-use items are skipped with a reason. "Your data" is shown, never offered for cleaning.
- No scanner/cleaner behavior change beyond what screens need.

## Open questions — decisions taken (safer option)

1. *Clean Up also empties the Trash?* **No.** Items stay in the Trash so Put Back works; the Done screen links to it.
2. *Keep the 20/30/50 % free goal?* **Dropped from v2** (not in any v2 board); the warning level line uses the existing low-space threshold.
3. *Dev Data rows get checkboxes (Clean Selected)?* **Yes** — the v2 treemap is selection-based; List mirrors it.
4. *24 h Undo window vs Put Back?* **Rely on Put Back** (no new undo machinery).
5. *Weekly autopilot clean scope?* **Tool prunes only** (AutoPruner-eligible caches). Never project folders, apps or Docker volumes. Off by default.
6. *"Sample history" tag on charts* — shown only until 7 real days are recorded, then hidden.

## Steps

0. Plan + CLAUDE.md notes (this file).
1. Foundation: Lexend bundled + registered; `BSColor` category palette; `BSType` scale; page background; shell
   sidebar + page header; components — `BSCard`, `StatTile`, `Chip`, `BSSegmented`, `StickyActionBar`, `RingChart`,
   `BarChart`/`Sparkline` (Swift Charts), `Treemap`, `BubblePlot`, `ReceiptRow`.
2. Screens, one commit each: My Mac → Clean Up running/Done → Developer Data → Projects → Docker → Apps → Smart Care → Menu bar.
3. Data: `daily_samples` table + recorder + forecast; app usage; Docker cache; autopilot scheduler (some of it lands
   with the screen that needs it, to keep every number real).
4. Full build + tests after each step; commit per screen.

## Status log

(updated as work lands — see the bottom of this file)
