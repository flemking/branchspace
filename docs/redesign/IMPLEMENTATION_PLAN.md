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
1. *Keep the 20/30/50 % free goal?* **Dropped from v2** (not in any v2 board); the warning level line uses the existing low-space threshold.
2. *Dev Data rows get checkboxes (Clean Selected)?* **Yes** — the v2 treemap is selection-based; List mirrors it.
3. *24 h Undo window vs Put Back?* **Rely on Put Back** (no new undo machinery).
4. *Weekly autopilot clean scope?* **Tool prunes only** (AutoPruner-eligible caches). Never project folders, apps or Docker volumes. Off by default.
5. *"Sample history" tag on charts* — shown only until 7 real days are recorded, then hidden.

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

All on `redesign-v2`, not pushed. `swift build` clean, `swift test` 197 tests green. The bundled app launches on a
fixture workspace and stays up; **no screen has been checked visually yet**.

| Commit | What | Real vs. stubbed |
|---|---|---|
| `013d072` | Foundation: Lexend, palette, cards, charts, grouped sidebar | — |
| `45bb741` | `daily_samples` (V6), `TrendsStore`, `Forecast` | Free space recorded on each disk reading (≤ hourly), Docker cache on each read, app last-used days on each apps read |
| `1b214bd` | My Mac | All real. "macOS & other" has no breakdown (no data source) |
| `063fe4b` | Clean Up running + Done, one `cleanup:<id>` summary receipt per run | All real; running line shows the step's command, not live output |
| `153ad50` | Developer Data (treemap + List, Clean Selected) | All real |
| `b9e07a7` | Projects (Overview + Worktrees merged, bubble map, Folders card) | All real; "Not scanned" sized from the disk walk |
| `5230958` | Docker (usage bar, build-cache history, three lanes) | All real; volumes removable by hand (see below) |
| `aeeb0d4` | Apps (recency bar, split rows, leftovers, installers, 12-week inspector) | All real; days-opened only as good as how often apps are read |
| `3c06490` | Smart Care (status, recovered, weekly chart, Autopilot rules, Noticed) | All real |
| `df3dd4a` | Menu bar extra | All real |

### Decisions taken while building (safer option)

- Idle threshold stays the scanner's **30 days**, not the mockup's 45 (owner's call). The Projects map's idle zone starts at 30.
- Weekly safe clean = existing automatable tool prunes only, **Sundays from 03:00, once the Mac has had no input for
  10 minutes** (owner's call). Checked every 10 minutes; a Mac asleep at 03:00 catches up on the next idle check.
  Switching it on starts the schedule from then (no immediate run). No longer needs Smart Scan. Autopilot prunes are
  marked `devdata:auto:<target>` to chart them apart.
- **Pause 1 h** (menu bar quick action, replacing "Smart Care"; Resume there or in Smart Care) holds Autopilot and
  cleanup reminders. Disk warnings still show.
- **Noticed items can be dismissed** (×): hidden for 7 days, then back if they still apply.
- **Monthly report** rule (off by default, free): a notification from the first Monday 09:00 on last month — what came
  back (and how much by Autopilot) and how free space moved. Turning it on starts with next month's report.
- Recovered totals skip `cleanup:` summary receipts (each step keeps its own receipt), so nothing counts twice.
- Apple's own apps outside the App Store are never offered (Apps page and My Mac planner).
- Docker build cache uses the gentler prune; the v1 "clean everything" (`builder prune -a`) is gone from the page.
- **Docker page: build cache by age (owner's call).** `docker system df -v` does give each entry's `LastUsedAt`
  (or `CreatedAt` if never used). Safe to remove holds only unused cache no build used in 7+ days, cleaned with
  `docker builder prune -f --filter until=168h`; newer unused cache sits in Keeps running as "Recent build cache".
  Clean Up and Autopilot keep pruning all unused cache, as before.
- Project Clean, Dev Data Clean and Docker Clean all run through the Clean Up sheet (receipt + skipped reasons).
- Smart Care's "safe to clean" insight opens My Mac rather than starting a clean without confirmation.
- **Docker volumes are removable (owner's call).** Only unattached volumes, never ticked for you, never in Clean Up
  or Autopilot. Ticking one adds `docker volume rm <name>` (unforced, one per volume, so Docker refuses one a container
  uses; the run stops at the first refusal) to the Docker page's Clean, behind a destructive confirmation that says
  they don't go to the Trash. Each run writes a `devdata:docker-volumes` receipt.
- **`brew cleanup` on My Mac (owner's call).** The Homebrew slice's card shows "Run brew cleanup" when brew is
  installed. It opens the existing Homebrew target's review (in-use check, receipt); no new cleaning code.
- **"Not scanned · N GB" (owner's call).** Sized from My Mac's disk walk (no extra walk; nested folders once).
  Folders the walk didn't reach are counted as "not measured"; with no walk yet it shows the folder count.
- **No 24 h Undo window (owner's call).** Put Back from the Trash is the way back; nothing new was built for it.

### Not built — the mockups imply a behavior change

None left: every one has an owner's call above.

### Screen-by-screen check against the v2 boards (2026-11-14)

Fixed: My Mac kind names ("Project builds", "Developer tools", "Music & photos", "Homebrew & libraries") and
sentence-case buttons; green Smart Care switches; "Select all idle"; Docker subtitle running count; Apps subtitle
copy and untruncated recency chips.

Kept on purpose (safer, or real data):

- My Mac's side card opens the review ("Review project builds") instead of the board's direct "Clean 18.7 GB from
  idle projects". The Map/List switch, Full Disk Access banner and sticky Clean Up bar are app additions. A ring
  slice with no data (Media without Full Disk Access) has no chip.
- Smart Care shows the real low-space threshold and the system countdown format ("5 hrs, 47 min"); the Smart Scan
  and Dock badge rules are extra.
- Projects legend follows the 30-day idle call, not the board's 2 weeks / 2–6 weeks / 45+. "N paths couldn't be
  read" is an app addition.
- Developer Data matches; the inspector and swap-memory card are additions.
- **Apps opens on "Not used 30+ days" (owner's call)**, with an "All N apps" link back to the full list. That segment
  replaces "1–2 months ago" and "Not used in 2+ months". My Mac's app suggestions use the same 30 days
  (`MacCleanupPlanner.idleDays`, was 60); they are still never ticked for you.
- Apps hides the Leftovers and Installers cards when they're empty (always the case without Full Disk Access).
- The menu bar and the Clean Up / done sheets were compared by copy only (opening them needs a clean); copy matches.

Built from the boards (owner's call, 2026-11-14):

- **Apps segments as on the board**: Used this week, Used this month, Not used 30+ days, Leftovers, Installers and a
  locked "N other apps", plus the board's "All N as a list" in the toolbar (it replaces the "All N apps" link).
  "Other" is Apple's own apps and apps under 300 MB (`MacCleanupPlanner.appMinimumBytes`), the same rule as My Mac's
  suggestions, so "Not used 30+ days" matches them. "Never seen in use" folds into "Not used 30+ days" (the board
  files apps not opened in 12 weeks there, and the planner already counted them as unused). Leftovers and Installers
  are always in the bar, even empty; an empty one without Full Disk Access says so, with Open Settings. Their cards
  stay, under any app segment when they have items, as on the board. Nothing is pre-ticked; open apps can't be ticked.
- **Docker "Every item"** (toolbar, beside Refresh) switches the page to a list with Images, Containers, Volumes and Build cache tabs, each row with a status chip. Ticks are the lanes' own, so both views clean the same selection: unused images and 7+ day cache start ticked, unattached volumes only by hand, containers and anything in use are locked. Build cache is listed by group (7+ days, recent, in use), not per layer.
- **Docker build-cache axis** reads "2 weeks ago … Today": the card draws the last 14 days of history; until history covers them the left end says how far back it goes ("Yesterday", "5 days ago").
- **Docker engine name** in the title ("OrbStack · 20 images · …"), from a read-only `docker info --format '{{.OperatingSystem}}|{{.Name}}'`: OrbStack, Docker Desktop, Colima or Rancher Desktop; hidden for anything else.
- **Projects: "Selected projects" under the chart**, one row per selected project with × to drop it, as on the board. The old checklist stays, folded, as "All N projects on the map": the bubbles can't be reached by keyboard or VoiceOver, so it is the way to select without a mouse.

Open — the boards differ and need an owner's call: none left.
