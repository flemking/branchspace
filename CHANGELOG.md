# Changelog

## Unreleased

- **Updates say they're there.** A new version shows in the menu bar and at the foot of the sidebar, with **Restart to Update** when it's already downloaded. Before, it waited silently until you quit. The button waits while a cleanup is running.
- **It checks every 4 hours**, not once a day.

## 1.3.1

- **External drives show their real free space.** macOS reports none for external drives and disk images in the way BranchSpace asked, so it said "0 KB left". Fixed.
- **The cleanup notice no longer covers the button bar.**

## 1.3.0

- **Free and open source.** Every feature is free, under the MIT license. There is nothing left to buy.
- **It checks the whole Mac.** There is no folder to choose any more: BranchSpace looks for projects everywhere in your home folder. Tools' own hidden folders (`~/.nvm`, `~/.pyenv`…), Library and the Trash are left alone. Already using it? Settings → Locations → **Check Whole Mac**. You can still keep it to a few folders.
- **Big scans finish.** Scanning many repositories could run out of open files partway and skip the rest. Fixed.
- **It works by itself.** One switch, **Keep It Running**, opens BranchSpace at login, keeps it in the menu bar and turns on the weekly clean. The menu bar is for everyone, ⌘Q closes the window and keeps watching (⌥⌘Q quits completely), and BranchSpace tells you when macOS is blocking its notifications.
- **The number you see is the number you get.** My Mac counts only what one click gives back. What an open app holds, what only a full wipe would remove ("up to") and what waits in the Trash are listed apart.
- **It says why.** After a cleanup, **Still here, and why** lists what stayed and what to do about it: quit the app and clean, clear it all, or empty the Trash. Before a cleanup, rows blocked by an open app name it and offer to quit it.
- **One item in use no longer stops the rest.** Only the item something is running from is kept.
- **Docker, the same everywhere.** My Mac, Free Space Now and the Docker page now agree on unused build cache; recent cache has its own row you can untick.
- **Easier pages.** Inspectors open only when something is selected, My Mac asks for one thing at a time, Activity groups by day with totals.

## 1.2.0

- **A new look.** Every screen is redrawn: the Lexend typeface, one colour per kind of data, cards and charts, and a sidebar in groups with badges. My Mac opens on a map — a ring of what fills the disk, a card for the slice you pick, a 30-day free-space chart that says when the disk will be full, and three cards to clean from. List mode keeps the familiar rows.
- **Smart Care and Autopilot.** A new page shows what BranchSpace noticed (the disk filling up, Docker's build cache growing, idle projects, leftovers, installers), what you and Autopilot recovered this month, and the rules it follows. The weekly safe clean (Pro, off by default) runs on Sunday from 03:00 once the Mac has been idle for 10 minutes, and a monthly report can sum it up. Noticed items can be dismissed for a week.
- **The menu bar, redone.** A live ring with what's ready and what's free, when the disk will be full, the last 7 days of free space, Clean Up, the latest thing Smart Care noticed, and Pause 1 h for Autopilot and reminders.
- **Clean Up shows its work.** While it runs you see each step and the command it runs; when it's done, what was freed, before and after, and any step that was skipped and why, with Run again. Each run is saved as one receipt in Activity.
- **Projects on a map.** Overview and Worktrees are one page now: a bubble map of your largest projects by size and last change, with idle projects selected for you, the selection listed beside it, and the folders BranchSpace doesn't scan yet sized from the disk walk. Folders still go to the Trash, with Put Back.
- **Developer Data on a map.** A treemap of everything found, coloured by kind; your own data is striped and only shown. Tick blocks or rows and **Clean Selected**.
- **A Docker page.** What Docker uses, split into in use, safe to remove and check first, with the engine's name (OrbStack, Docker Desktop, Colima or Rancher Desktop) and two weeks of build-cache history. Safe to remove holds unused images and build cache unused for 7 days or more; volumes no container uses can be ticked by hand and are removed only after a warning, since they skip the Trash. **Every item** lists each image, container, volume and cache entry.
- **Apps by when you last used them.** A bar groups apps used this week, this month and not for 30 days or more, plus leftovers and installers; the page opens on "Not used 30+ days". Each app shows what it keeps in your Library and the days it was opened over the last 12 weeks. My Mac now suggests apps unused for 30 days, not 60.
- **Run brew cleanup** from the Homebrew slice on My Mac.
- **Updates in Settings → About:** check automatically, download and install automatically, or Check Now.
- **My Mac: the whole disk, and one Clean Up.** A new first screen walks your home folder, Applications, Homebrew and /Library once (about two minutes for 5 million files, read-only). A storage ring shows what fills the disk — rebuildable project data, developer tools, apps, app data, documents, media, the Trash, macOS — and the big number is what's ready to clean, with how much you'll have free afterwards. **Clean Up** runs everything selected in one go: cache prunes and Docker leftovers with the tools' own commands, then apps, leftovers and installers you added to the Trash; idle projects' folders open their usual review at the end. Rows come in three groups — **Safe to clean** (selected for you), **Worth a look** and **Apps you may not need** (add any with a checkbox) — and every row's chevron shows exactly what it would clean. **Every folder, by size** lists the big folders three levels deep.
- **It looks after itself.** BranchSpace now measures the whole Mac on its own — 15 seconds after launch, then every six hours, reading sizes only — so My Mac is ready when you open it. The Dock icon shows how much is safe to clean, the menu bar gets a **Clean Up** button, and when 5 GB or more is ready a notification says so (at most every three days, never while BranchSpace is in front) with **Clean Up…** right on it. Each of these can be switched off in Settings → Disk.
- **Developer Data acts.** **Clean All** in the header cleans every item that can be cleaned, keeping what's in use, one after another; each row has its own **Clean…** (or Show in Finder for folders that are only shown).
- **Projects BranchSpace doesn't scan yet.** The walk finds `node_modules`, `.next`, Rust `target` and other rebuildable folders anywhere (next to their project file), and My Mac groups the ones outside your scanned folders into the folders to add — on one Mac, 70 GB of the 85 GB found sat in folders that weren't scanned.
- **Apps.** A new section lists every app with its size, the data it keeps in your Library (Application Support, caches, containers, preferences, logs…) and when it was last used. Folders no installed app claims are listed as leftovers, and installers in Downloads as installers. What you choose moves to the Trash, app and data together, with Finder's Put Back. Open apps are never moved.
- **Privacy first.** Without Full Disk Access, folders macOS protects (Music, Photos, Desktop, Downloads, other apps' data) aren't read, so no permission prompts appear out of nowhere; My Mac says what wasn't measured and opens the right System Settings pane.
- **More developer data:** node-gyp headers, uv's Python versions and tools, the Android SDK and emulators, rembg and Bark models, Unsloth, Codex generated images, Superpowers worktrees, opencode, and Chrome, Slack and Claude desktop caches.
- **Old build data to the Trash, with Put Back (Pro).** Xcode DerivedData and archives, device support files, old Playwright browsers, npx downloads, Cargo, Gradle and Maven, old Hugging Face models, Codex sessions and editor caches can now be cleaned from Developer Data. Keeping what's in use follows a rule you can read — DerivedData built in the last 14 days stays, archives younger than 180 days and the newest one stay, the newest revision of each browser stays — and the inspector lists every item with why it stays or goes. Put Back works from the toast and from Activity.
- **Simulator runtimes.** Each iOS runtime takes 8 GB or more in /Library/Developer/CoreSimulator, where BranchSpace couldn't see before. It now asks simctl, and deletes the runtimes no simulator uses while keeping the newest of each platform.
- **AI tools.** Antigravity's browser recordings get their own row and can go to the Trash (they reached 14 GB on one Mac). Codex runtimes and the Claude desktop app's agent sessions are now shown. A folder inside another one — the recordings inside `.gemini` — is counted once.
- **Free space now** offers old Trash-target items and unused simulator runtimes, never chosen for you. What moves to the Trash is shown as moved, not freed, with Delete from Trash right after the run.
- **What grew.** After a few days of scans, Developer Data shows "+X this week" beside what grew, and low-disk warnings name the biggest grower.
- **Codex task folders.** With Pro, `~/Documents/Codex` is scanned like the other agent folders once you already scan something in Documents.
- **More honest figures.** Automatic Docker prunes now count only untagged images and build cache — what they actually remove — so they no longer run for space they can't free. Node, Python and Rust toolchains, Ollama models and Claude Code transcripts are now shown only: removing them blindly could break a project or lose memory. Because of this, the "up to" headline can be lower than before.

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
