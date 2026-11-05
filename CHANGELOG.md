# Changelog

## Unreleased

- **Smart Scan.** The new home screen. One round Scan button looks at your projects, developer caches, Docker and BranchSpace's items in the Trash all at once, then shows what it found as four tiles — Project junk, Developer caches, Docker, Trash. Check what you want, press Clean. Caches and Docker clean straight away; project folders still go through the usual review. It replaces Overview.
- **Space Lens.** A bubble map of any folder — Home by default — sized by what each item takes up. Click a bubble to open it, check what can go and move it to the Trash, with Undo right after. Source code, Git history, standard macOS folders and other apps' data are locked, and inside a project only build folders can go. Free.
- **Xcode DerivedData can be cleaned.** So can npx packages, the Cargo registry, Gradle caches and VS Code and Cursor caches: they go to the Trash with a receipt and Put Back, never while Xcode or the tool is running.
- **One-button start.** The first launch no longer asks for folders: BranchSpace finds where your projects live (`~/Developer`, `~/Projects`, `~/Code`…) and runs the first Smart Scan. Choosing folders yourself is still one click away.
- **It checks for you.** A quiet Smart Scan runs when BranchSpace opens and once a day while it's running; the sidebar shows what's waiting, and a notification tells you when more than 5 GB has piled up (at most every three days). Turn it off in Settings → General.
- **Clearer names.** Worktrees is now Projects and Activity is now History.

## 1.1.1

- **Fixed:** the PRO badge next to Run… in Developer Data was cut off. It now sits beside the button.
- **Big folders BranchSpace can't clean are now pointed out.** Free space now lists folders of 5 GB or more that hold your own data or belong to another app — Gemini and Antigravity, Hermes, and the Claude desktop app's virtual machine — so you know where the space went, and can show them in Developer Data. BranchSpace still doesn't touch them.

## 1.1.0

- **BranchSpace now watches your disk.** It checks free space in the background — more often the lower it gets — and warns you before the disk fills, with how long it will last at the current rate. The warning is free. BranchSpace keeps running after you close the window so it can warn you; turn that off in Settings → Disk, where you can also set the limits and have it open at login.
- **Free space now.** From a warning, the menu bar or View → Free Space Now… (⇧⌘F): one ranked list of everything worth freeing — cache prunes, unused Docker images and build cache, rebuildable folders of idle projects, and BranchSpace's items in the Trash. Pro runs the safe ones in one click; folders still go through the usual review, and nothing is removed without a receipt.
- **Safe prunes that run by themselves (Pro).** When the disk is almost full, BranchSpace runs only each tool's own prune — uv, npm, pnpm, Homebrew, Go, Docker's build cache and untagged images — at most once every six hours per tool and never while the tool is running, then tells you what came back. Switch it off in Settings → Disk.
- **Finds much more.** Rust `target`, Python `.venv` and caches, Swift `.build`, Gradle, CocoaPods, PHP and Terraform folders are now recognised, including inside sub-projects like a Tauri app's `src-tauri/target` or a monorepo's `frontend/node_modules`. Each still needs its project file beside it, must be untracked and (for build output) ignored by Git, and can be put back from the Trash. Build folders that build tools fill with cloned dependencies no longer count as nested repositories.
- **More agent worktrees.** Superpowers' worktrees (`~/.config/superpowers/worktrees`) are scanned automatically with Pro, like Codex, Cursor and Windsurf.
- **Much lighter scans.** Measuring a large Rust or Node project used hundreds of megabytes of memory and now uses a few; scans are about twice as fast.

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
