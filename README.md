# BranchSpace

BranchSpace is the storage lifecycle manager for Git worktrees and developer projects.

It discovers real repositories, branches, worktrees, package managers, and generated data on your Mac. It explains what is safe to reclaim before it changes anything.

## Editions

- **Basic** is the open-source, free-forever edition. It scans local project folders, analyzes storage, moves approved generated data to Trash, and records cleanup history.
- **Pro** adds signed offline entitlements, smart recommendations, bulk hibernation, one-click Wake, automation, notifications, a menu-bar companion, and advanced local intelligence.

## Local development

Requirements:

- macOS 14 or newer
- Xcode 26 or a compatible Swift 6 toolchain
- Node.js 24 or newer for the landing site

Run the Swift tests and CLI:

```sh
swift test
swift run branchspace scan /path/to/Projects
swift run branchspace plan /path/to/Projects
swift run branchspace wake /path/to/project
```

Build and launch the native app as a real `.app` bundle:

```sh
./script/build_and_run.sh
./script/build_and_run.sh --verify
# Build a bundle without launching it (used by release signing)
./script/package_app.sh
```

Run the landing site:

```sh
cd landing
npm install
npm test
npm run typecheck
npm run build
npm run dev
```

## Safety promise

BranchSpace never uses shell deletion for cleanup. The safety engine protects source code, Git metadata and branches, lockfiles, environment files, project configuration, scan roots, and paths outside the selected project boundary. Basic cleanup moves only approved generated paths to macOS Trash. Pro hibernation is explicit and records a receipt.

Core scanning is local-only. The app does not require an account, admin privileges, cloud access, or automatic telemetry.

The signing and notarization workflow is intentionally separate from local development and requires release-only Apple secrets.

## Repository layout

```text
apps/macos/                         Native SwiftUI app, CLI, menu bar target
packages/shared-models/             Shared domain contracts
packages/scanner-core/              Local project discovery
packages/git-engine/                Git repositories and worktrees
packages/storage-engine/            Allocated/logical storage measurement
packages/safety-engine/             Protected paths and cleanup execution
packages/persistence/               Versioned local SQLite history
packages/pro-services/              Pro recommendations and automation contracts
landing/                            Next.js marketing site and Worker boundary
docs/                               Product, architecture, safety, roadmap
```

## License

Basic and shared engine code are Apache-2.0. Pro-only commercial implementation targets are kept behind the edition boundary described in `docs/ARCHITECTURE.md`.
