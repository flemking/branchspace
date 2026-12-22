# BranchSpace

The free, open source Mac cleaner for developers.

BranchSpace watches your disk in the background and gives back the space that package caches, Docker, old builds, idle Git worktrees and unused apps take. It tells you what it freed, what it left, and why.

## What it does

- **My Mac:** checks the whole Mac with no setup and cleans what is safe in one click.
- **Runs by itself:** opens at login if you say yes, stays in the menu bar, warns you before the disk fills, and prunes caches on Sundays while the Mac is idle.
- **Developer data and Docker:** cleans with each tool's own command and keeps what is in use.
- **Projects and worktrees:** moves rebuildable folders to the Trash, with Put Back.
- **Apps:** finds apps you don't use, their leftovers, and old installers.
- **Honest results:** if an open app holds space back, BranchSpace names it and offers to quit it.

## Download

Get **[BranchSpace.dmg](https://branchspace.flemking.com/download/BranchSpace.dmg)** from [branchspace.flemking.com](https://branchspace.flemking.com), open it, and drag BranchSpace into Applications. Requires macOS 26 or later (Apple silicon or Intel).

## Releasing

Maintainers release from a Mac that holds the Developer ID certificate:

1. Bump `CFBundleShortVersionString` in `apps/macos/BranchSpaceApp/Info.plist`, add a `## <version>` section to `CHANGELOG.md`, and commit.
2. Run `script/release.sh <version>`. It tests, builds a universal DMG, signs and notarizes it, tags, deploys the site with the signed update feed, and creates the GitHub release. Nothing is published unless notarization succeeds.

Updates are signed with an EdDSA key kept in the maintainer's login keychain (account `branchspace`); its public half is `SUPublicEDKey` in `Info.plist`. Your own builds are signed ad hoc and need none of this.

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
packages/devdata-engine/            Developer caches, Docker, simulators
packages/persistence/               Versioned local SQLite history
packages/pro-services/              Recommendations and automation contracts
landing/                            Next.js marketing site and Worker boundary
docs/                               Product, architecture, safety, roadmap
```

## License

MIT, see `LICENSE`. The bundled Lexend font is under the SIL Open Font License (`apps/macos/BranchSpaceApp/Resources/Fonts/OFL-Lexend.txt`).

Contributions are welcome: start with `CONTRIBUTING.md`.
