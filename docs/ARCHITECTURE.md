# BranchSpace architecture

The repository is a SwiftPM-first monorepo. The root `Package.swift` is the reproducible build graph; `apps/macos/BranchSpace.xcworkspace` gives Xcode a native workspace entry point.

## Boundaries

- `BranchSpaceModels` owns Codable value types shared by engines, CLI, persistence, and UI.
- `GitEngine` executes Git with direct argument arrays and parses repository/worktree metadata.
- `StorageEngine` measures logical bytes, allocated bytes, resource identifiers, and hard-link reuse.
- `SafetyEngine` owns protected-path policy, generated-path rules, fingerprints, cleanup plans, receipts, and Wake command construction.
- `ScannerCore` composes Git, storage, and safety inputs into real scan results.
- `BranchSpacePersistence` stores receipts in a versioned local SQLite database.
- `ProServices` owns Pro-facing recommendation, agent, licensing boundary, LaunchAgent, and Wake process contracts.
- SwiftUI owns presentation and user intent, never filesystem policy.
- `landing/` is a static Next.js site. `landing/worker` is the narrow Cloudflare Worker boundary for release metadata and future licensing handoff.

## Data flow

`selected root → scanner → repository/worktree metadata → project metadata → storage measurement → safety classification → cleanup plan → user confirmation → receipt`

Plans include a fingerprint of the project and candidate paths. Execution fails closed when the plan no longer matches the current filesystem state.

## macOS app UI

The app (`apps/macos/BranchSpaceApp`) targets macOS 26. Its visual rules live in `apps/macos/DESIGN.md`; tokens and
shared components live in `Views/DesignSystem/`.

- `AppModel` is the composition root views read from the environment. It owns navigation, selection, the inspector and
  the cleanup sheet, and forwards to `ScanController`, `CleanupController` and `HistoryStore`.
- Views never read the scan's raw, fast-changing state (`projects`, `scanProgress`). They read
  `AppModel.presenter` (`WorkspacePresenter`), which republishes it at a pace the window can take.
- Presentation values in `Stores/Presentation/` are pure and tested: `WorkspaceSnapshot` (rows, groups, totals in one
  O(n) pass), `LiveScanStatus`/`ScanStatusText`, `WorktreeListPresentation`, `CleanupTrustSummary`,
  `ReceiptPresentation`.

### UI update cadence

A scan publishes rows and progress every 100 ms. Reading that directly re-rendered the whole shell ten times a second,
which reloaded the sidebar mid-click. The presenter splits the stream:

| Value | Changes | Read by |
|---|---|---|
| `scanStatus` | every progress drain (≤10 Hz) | the toolbar scan control only |
| `snapshot` | at most every 500 ms while scanning, with a trailing publish; at once otherwise | Overview, Worktrees, inspectors, menu bar |
| `sidebarBadge` | scan boundaries only (finished, cancelled, failed, new root, cached results) | the sidebar |

Every presenter write is equality-gated. `ShellChurnTests` guards the cadence, and DEBUG builds log body evaluations per
second (`RenderProbe`, category `render`). `script/make_fixture_workspace.sh` plus `BRANCHSPACE_ROOT` and
`BRANCHSPACE_SCAN_DELAY_MS` reproduce a long scan on throwaway data without touching the saved root.

## Edition boundary

Basic and shared engines are Apache-2.0. Pro-specific product packaging and commercial services can consume the public engine contracts without moving license or payment concerns into the safety engine.
