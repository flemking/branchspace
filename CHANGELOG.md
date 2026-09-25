# Changelog

## Unreleased

## 1.0.1

- **Send us feedback.** Help → Send Feedback… (or Settings → About) opens an email to the developer with your BranchSpace and macOS versions filled in. You write it and send it yourself; nothing is sent automatically.
- **Help → BranchSpace Website** opens the site, with guides on reclaiming Docker and developer-cache space.

## 1.0.0

- **BranchSpace Pro is here.** Everything that finds and measures your space stays free forever. Pro — $7.99 once, no subscription — adds one-click Clean Up of every dormant worktree, cleaning developer caches and Docker with each tool's own command, unlimited folders, one-click Wake and more. Your first one-click Clean Up is free. Buy it from the website, then paste your key in Settings → License; each key activates one Mac, and you can move it anytime.
- **Signed and notarized by Apple.** BranchSpace now opens like any other Mac app — no more "Open Anyway" in Privacy & Security.

## 0.11.0

- **Clean developer data in one click.** Each item in Developer Data can now be cleaned right from its inspector, with the tool's own command — `uv cache prune`, `pnpm store prune`, `brew cleanup` and more. Keeping what's in use comes first; cleaning everything is a separate choice. You review exactly what will run first, watch its log, and see the space that actually came back. Every cleanup is recorded in Activity.
- **Nothing runs while it's in use.** If the tool — or anything using its files — is running, BranchSpace tells you what, and you can check again once you've quit it.
- **Docker.** A new section shows your images, build cache, containers and volumes, and what removing each unused image would free. Remove the images you pick, or unused build cache, in one step. Containers and volumes hold your data, so BranchSpace never removes them, and it never forces Docker to remove anything.
- **Docker sizes straight from Docker.** OrbStack's figures are now read from Docker itself, and the Docker section and Developer Data show the same numbers.

## 0.10.0

- **Developer Data.** A new section (⌘4) that finds what developer tools keep outside your projects — package caches (uv, npm, npx, pnpm, Yarn, Bun, pip, Homebrew, Go, Cargo, Gradle, Maven, CocoaPods, SwiftPM), Xcode data, Docker and OrbStack, Node/Python/Rust versions, test browsers, AI models and AI agent logs — and measures what each could honestly give back. Folders that hold your settings or history are shown but never counted as cleanable.
- **Memory on your disk, explained.** When apps need more memory than your Mac has, macOS writes the overflow to swap files that rarely shrink. BranchSpace now shows how much, which apps use the most memory, and that a restart gives it back.
- **Delete BranchSpace's folders from the Trash.** Free the space from your cleanups right away without emptying the rest of your Trash. Only the exact folders BranchSpace moved are deleted.
- Each item shows why cleaning it is safe, the exact command to clean it (keep-what's-in-use first), and where it lives.

## 0.9.3

- **Agent worktrees, found for you.** BranchSpace now scans the folders where AI agents keep their worktrees — Codex, Cursor, Windsurf and Conductor — as soon as they exist, and names them after the agent. Remove one and it stays removed.
- **Clearer names for agent runs.** Worktrees an agent checked out without a branch show as "Codex · 6362" instead of "HEAD".
- **Reviews promise only what you'll get back.** The review, its button and the confirmation now show what moving each folder actually frees — the same figure as the Overview — even for dependencies cloned from a package manager's store.
- **An accurate Trash total.** The sidebar's "in the Trash" figure only counts folders that are really still there, even when the Trash reuses a name like node_modules.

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
