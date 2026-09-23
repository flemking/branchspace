# BranchSpace

BranchSpace is the storage lifecycle manager for Git worktrees and developer projects.

It discovers real repositories, branches, worktrees, package managers, and generated data on your Mac. It explains what is safe to reclaim before it changes anything.

## Editions

- **Basic** is the open-source, free-forever edition. It scans local project folders, analyzes storage, moves approved generated data to Trash, and records cleanup history.
- **Pro** adds signed offline entitlements, smart recommendations, bulk hibernation, one-click Wake, automation, notifications, a menu-bar companion, and advanced local intelligence.

## Download

Get **[BranchSpace.dmg](https://github.com/flemking/branchspace/releases/latest/download/BranchSpace.dmg)** from the [latest release](https://github.com/flemking/branchspace/releases/latest), open it, and drag BranchSpace into Applications. Requires macOS 26 or later (Apple silicon or Intel). More at [branchspace.flemking.com](https://branchspace.flemking.com).

Early builds aren't notarized yet: on first launch, open **System Settings → Privacy & Security** and click **Open Anyway**.

## Releasing

Bump `CFBundleShortVersionString` in `apps/macos/BranchSpaceApp/Info.plist`, add a `## <version>` section to `CHANGELOG.md`, then push a matching tag (`git tag v0.9.0 && git push origin v0.9.0`). The Release workflow tests, builds a universal DMG and publishes it. Add the `APPLE_*` secrets to sign with Developer ID and notarize.

## Local development

Requirements:

- macOS 26 or newer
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

BranchSpace never uses shell deletion for cleanup. The safety engine protects source code, Git metadata and branches, lockfiles, environment files, project configuration, scan roots, and paths outside the selected project boundary — see `docs/SAFETY.md` for the full model, including the tiered, Git-aware candidate rules and the fail-closed in-use check.

Every cleanup review is confirmed before anything changes, moves only approved generated paths to the macOS Trash, and is recorded as a receipt you can review or undo — **Put Back** restores the exact folders a cleanup moved, and **Show in Trash** reveals them in Finder.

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
