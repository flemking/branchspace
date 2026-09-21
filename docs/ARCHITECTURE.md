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

## Edition boundary

Basic and shared engines are Apache-2.0. Pro-specific product packaging and commercial services can consume the public engine contracts without moving license or payment concerns into the safety engine.
