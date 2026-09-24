# Changelog

## Unreleased

## 0.9.2

- **Honest numbers for cloned files.** Some tools — Bun, `cp -c`, Finder duplicates — share disk blocks between copies (APFS clones). Removing one of those copies frees nothing, so BranchSpace no longer counts them as recoverable, and says so on the worktree.
- **See what's waiting in the Trash.** Cleanups go to the Trash, and the space only comes back once it's emptied. The sidebar now shows how much is still there, with a click to open the Trash in Finder, and updates when you come back to BranchSpace.

## 0.9.1

- **Automatic updates.** BranchSpace now keeps itself up to date: it checks for new versions (after asking you once), and every update is verified before it installs. Or choose BranchSpace → Check for Updates….
- **Wake.** Reinstall a worktree's dependencies from its lockfile right from the inspector or a cleanup receipt, with the install log in view and install scripts disabled.
- **Early access.** Every feature is free until BranchSpace Pro goes on sale. Settings → License shows where things stand.
- The Dormant figure on the Overview now says how many dormant worktrees hold the recoverable space.

## 0.9.0

The first public release.

- **One-click cleanup.** Scan your project folders, then Clean Up gathers the rebuildable data in every dormant worktree — dependencies, build output, caches — into one review that says what changes, why it's safe, what stays untouched, and how to restore.
- **Trash first, Put Back anytime.** Approved folders move to the Trash, never deleted outright. Undo with ⌘Z, or Put Back from Activity; every cleanup keeps a receipt and a reinstall command.
- **Built for agent worktrees.** Claude Code, Cursor and Codex checkouts show up by branch, with how long each has been idle and what it holds.
- **Several folders at once.** Add folders from the sidebar, by drag and drop, or with ⌘O; they're scanned together.
- **Never touches your work.** Source, Git history and branches, lockfiles, environment files, project configuration and uncommitted changes are protected, and Git state and running processes are checked again right before anything moves.
- **A native macOS 26 app**, with a Liquid Glass interface, keyboard shortcuts for the whole flow, and an optional menu bar extra.
- **Local only.** No account, no uploads, no telemetry.
- The `branchspace` command-line tool can scan, analyze, plan, apply and wake from Terminal.
