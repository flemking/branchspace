# Contributing to BranchSpace

BranchSpace is safety-sensitive software. Contributions should make the product easier to understand, test, and trust.

## Before opening a change

1. Read `docs/SAFETY.md` and `SECURITY.md`.
2. Add or update a test before changing behavior.
3. Run `swift test` for engine and app changes.
4. Run `npm test`, `npm run typecheck`, and `npm run build` for landing changes.
5. Keep project paths and filenames out of logs, fixtures, screenshots, and issue reports unless they are synthetic.

## Safety-sensitive changes

Changes to cleanup candidates, protected paths, process detection, storage estimates, restore commands, or permissions need:

- a temporary-fixture test;
- an explicit failure-mode test;
- an explanation of what remains untouched;
- updated safety documentation if the user-visible behavior changes.

## Style

Prefer focused Swift files and pure value types. Use direct process arguments instead of shell strings. Keep the SwiftUI app state-driven and desktop-native. Keep landing content semantic, responsive, and free of fake product data.

## Pull requests

Describe the user-visible behavior, the safety invariants, test commands run, and any platform limitations. Do not include real customer project names or paths.
