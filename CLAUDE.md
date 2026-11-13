# BranchSpace

## Project notes

- **Stack**: native macOS 26 app, Swift 6.2 + SwiftUI, SwiftPM only (`Package.swift` at the root). App target
  `apps/macos/BranchSpaceApp` (`AppModel` is the `@Observable` root; `Stores/` controllers, `Views/<Section>/`,
  design system in `Views/DesignSystem/`). Engines in `packages/` (scanner, git, storage, safety, devdata,
  persistence = SQLite `~/Library/Application Support/BranchSpace/history.sqlite`, pro-services). CLI in
  `apps/macos/BranchSpaceCLI`.
- **Build**: `swift build --product BranchSpaceApp`
- **Run**: `script/build_and_run.sh` (bundles to `dist/BranchSpaceApp.app`; `BRANCHSPACE_EDITION=pro` to test Pro;
  `BRANCHSPACE_ROOT=<fixture>` to scan a fixture; `script/make_fixture_workspace.sh` makes one).
- **Test**: `swift test` (Swift Testing). Delete `.build` when done if the disk is tight.
- **Design**: tokens/components in `apps/macos/BranchSpaceApp/Views/DesignSystem/`, rules in `apps/macos/DESIGN.md`.
  Redesign v2 mockups in `docs/redesign/mockups/*.dc.html` (v2 boards are the target; v1 are list fallbacks and the
  copy reference), plan and decisions in `docs/redesign/IMPLEMENTATION_PLAN.md`. Lexend is bundled in
  `apps/macos/BranchSpaceApp/Resources/Fonts` and registered at launch.
- **Safety rules** (never break):
  - While developing, never delete anything outside a temporary test fixture directory. No cleaning commands
    against the real home folder, Docker or Xcode — use dry runs or fixtures.
  - Pre-select only the "safe" class. Project folders, apps and leftovers go to the Trash (Put Back works). Caches
    use each tool's own prune command. Docker volumes are never pre-ticked and carry a warning.
  - Skip anything in use and say why. "Your data" is shown, never offered for cleaning.
  - Don't change scanner/cleaner behavior beyond what a screen needs.
