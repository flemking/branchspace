# BranchSpace 1.0 — launch kit

Ready-to-post copy for each channel. The first-person lines ("I run Claude Code, Cursor and Codex…") are a draft of your story — edit them to match what actually happened to you. Every number is from our own scan (say so) or a linked public source — see
`LANDING_BRIEF.md`. 1.0 is signed and notarized by Apple, and Pro is on sale. The growth plan (cadence, X and Reddit,
what to automate) is in `GROWTH_PLAN.md`.

**Links**
- Site: https://branchspace.flemking.com
- Download: https://branchspace.flemking.com/download/BranchSpace.dmg
- Pricing: Free forever; Pro $7.99 once, one Mac per key, first one-click Clean Up free. Closed source — never link the repo.
- Feedback: jb@webxify.com (or Help → Send Feedback… in the app)
- Hero video: `landing/public/app/hero.mp4` (25 s, no audio) · screenshots: `docs/marketing/screenshots/`

## Order of play (one launch day, then a week of follow-ups)

1. **Morning (US East, Tue–Thu):** Show HN. Stay in the thread for the first 3 hours; answer every comment.
2. **+1 h:** X/Twitter thread and LinkedIn post with the video.
3. **+2 h:** r/macapps (video post). Next days, one subreddit per day: r/ClaudeAI, r/cursor, r/ChatGPTCoding, r/git.
4. **Day 2–3:** Product Hunt (schedule for 00:01 PT), Lobsters (needs an invite), dev.to write-up, Indie Hackers.
5. **Ongoing:** answer existing complaints where BranchSpace genuinely helps — once per thread, disclose you built it.

## Show HN

**Title** (≤80 chars):
> Show HN: BranchSpace – reclaim the disk space your AI agents' worktrees use (macOS)

**Text:**
> I run Claude Code, Cursor and Codex in parallel, and each agent gets its own Git worktree. Every worktree gets its own node_modules and build cache, and my 500 GB Mac hit 97% full.
>
> BranchSpace is a native macOS app that finds every repository and worktree in the folders you choose, measures what each really occupies, and puts the rebuildable part of the idle ones — dependencies, build output, caches — into one review. Nothing moves until you approve it, it all goes to the Trash (⌘Z puts it back), and source, Git history, lockfiles, .env files and uncommitted work are never touched. Git state and running processes are re-checked right before anything moves.
>
> On my own home folder, one read-only scan found 27.6 GB rebuildable (37% of 75 GB measured), 13.5 GB of it in 21 worktrees I hadn't touched in weeks.
>
> It also maps what tools keep outside your projects — uv, npm and pnpm caches, Docker images and build cache, Xcode data, AI models — and cleans caches and Docker with each tool's own command, never touching containers or volumes. On my Mac that was another ~17 GB of unused Docker images and build cache.
>
> It's free, local only, no account, signed and notarized; a $7.99 one-time Pro adds one-click cleanup, cache and Docker cleaning, multiple folders and Wake. Native SwiftUI on macOS 26.
>
> I'd love feedback on the safety model and on what else it should treat as rebuildable.
>
> https://branchspace.flemking.com

## X / Twitter thread (attach the hero video to post 1)

1. Your agents clone. Your disk pays.
   BranchSpace finds the Git worktrees your AI agents left behind and gives their rebuildable space back — reviewed first, Trash first, ⌘Z to undo. Free, macOS. 🧵
2. Every Claude Code / Cursor / Codex task gets a worktree. Every worktree gets node_modules. One Cursor user hit 140 GB in a week: https://forum.cursor.com/t/windows-request-to-disable-automatic-worktree-creation-critical-disk-space-issue/146189
3. On my own Mac: 27.6 GB rebuildable, 37% of every project I have. 13.5 GB sat in 21 dormant worktrees.
4. It only moves data you can rebuild (dependencies, build output, caches). Source, Git history, lockfiles, .env files and uncommitted work never move. Git state and processes are re-checked right before cleanup.
5. One button: Clean Up. One review that answers what changes, why it's safe, what stays, how to restore. Everything goes to the Trash; Put Back anytime.
6. It also cleans what lives outside your projects — uv/npm/pnpm caches and unused Docker images — with each tool's own command. Containers and volumes are never touched.
7. Native SwiftUI on macOS 26, local only, no account, notarized. Free forever; Pro is $7.99 once. → https://branchspace.flemking.com

## Reddit

Read each subreddit's self-promotion rules first; post as the maker, reply to every comment, don't cross-post the same day.

**r/macapps** — title: `[Free] BranchSpace — reclaim disk space from dev worktrees and node_modules, with Put Back`
Body: the Show HN text, shortened to three paragraphs, plus the video.

**r/ClaudeAI / r/cursor** — title: `My parallel agents filled my disk with worktrees, so I built a Mac app to hibernate the idle ones`
Lead with the problem and the 13.5 GB-in-21-worktrees number; mention it reads Git's own worktree list, so it finds agent worktrees wherever the tool put them; end with the link. Show the agent-branches screenshot (`03-worktrees-inspector`).

## Product Hunt

- **Name:** BranchSpace
- **Tagline (≤60):** Reclaim the disk space your AI agents' worktrees use
- **Description (≤260):** BranchSpace finds dormant Git worktrees and gives their rebuildable space — node_modules, build output, caches — back in one reviewed click. Trash first, ⌘Z to undo, source and uncommitted work never touched. Free, local-only macOS app; Pro $7.99 once.
- **Gallery:** hero video, then 02 overview, 04 review, 05 reclaimed, 03 inspector, 06 activity.
- **Maker comment:** the Show HN story in 4 sentences + "ask me anything about the safety model".

## Helpful replies to existing threads (only where on-topic; disclose)

> I hit this too and built a free Mac app for it: it finds idle worktrees and moves only their rebuildable folders (node_modules, build caches) to the Trash after a review, with Put Back. Source and uncommitted work never move. https://branchspace.flemking.com — (I'm the author.)

Candidate threads: the Cursor forum post above, kontourai/station#516, anthropics/claude-code#92061 and #46444, and new "worktree disk space" questions on Stack Overflow / Reddit. Never paste this into unrelated issues.

## Directories and newsletters (one-time submissions)

- macOS: MacUpdate, AlternativeTo (as an alternative to npkill / CleanMyMac), Setapp is not a fit (free app).
- Lists: awesome-macos (apps section). Open-source-only lists no longer apply.
- Newsletters: iOS Dev Weekly / Swift News (SwiftUI angle), TLDR (submit link), Changelog News.

## Before posting — checklist

- [ ] https://branchspace.flemking.com loads; Download starts the DMG.
- [x] 1.0 is notarized: no Open Anyway step; `/download/BranchSpace.dmg.sha256` matches.
- [ ] Fresh-install test on a second Mac on macOS 26 (not the dev machine).
- [x] Support channel: jb@webxify.com, linked from the site footer, FAQ and the app's Help menu.
- [x] Apple Developer ID + notarization (releases: `script/release.sh`).
- [x] Test purchase with the internal 100% code (2026-09-25): checkout, receipt, activation.
