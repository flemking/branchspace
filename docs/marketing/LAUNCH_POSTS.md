# BranchSpace 1.0 — launch posts for X and Reddit

Ready to paste. Every number is from our own Mac (and the posts say so): the September 2026 scan on the site
(27.6 GB rebuildable, 13.5 GB in 21 dormant worktrees), the Docker inventory (98 images, 64 unused, about 17 GB of
unused images and build cache), and one evening of cleaning (9 GB → 29 GB free, after uv's cache and 52 unused
Docker images). The first-person lines are your story as it happened in this project — adjust the wording to sound
like you, but don't add numbers you didn't measure.

- Site: https://branchspace.flemking.com
- Price: free forever; Pro $7.99 once (one Mac per key), first one-click Clean Up free
- Media: everything is in `docs/marketing/launch-media/` (no client project names in any of it):

| File | Use it for |
|---|---|
| `hero-x-1862x1200.mp4` | X post 1 (sized to X's 1920×1200 limit, 25 s, no audio) |
| `hero-reddit-1920x1238.mp4` | r/macapps video post |
| `worktrees-inspector.png` | X post 2, r/ClaudeAI, r/cursor |
| `cleanup-review.png` | X post 3, r/ClaudeAI, r/macapps |
| `developer-data.png` | X post 4, r/macapps |
| `space-reclaimed.png` | X post 5 |
| `overview.png` | X post 6, r/macapps |
| `docker-after-cleanup.png` | optional for r/docker: after cleaning — 35 images all in use, 42 containers and 65 volumes untouched |

The worktree screenshots come from the demo workspace; Developer Data and Docker are this Mac after cleaning, cropped
so no Docker image names show. Never post an uncropped Docker Images or Volumes screenshot: the names are client
projects.

---

## X — launch thread

Post from your account, attach the hero video to post 1, pin the thread. Each post is under 280 characters.

**1/**
> My Mac ran out of disk space mid-session. Again.
>
> So I built BranchSpace: a native macOS app that finds the Git worktrees your AI agents left behind and gives their rebuildable space back — reviewed first, Trash first, ⌘Z to undo.
>
> Free. 🧵

**2/**
> Every Claude Code, Cursor or Codex task gets its own worktree. Every worktree gets its own node_modules and build cache.
>
> One scan of my home folder: 27.6 GB rebuildable. 13.5 GB of it in 21 worktrees I hadn't touched in weeks.

**3/**
> It never deletes a worktree. It moves only what you can rebuild — dependencies, build output, caches — into one review that says what changes, why it's safe, what stays, and how to restore.
>
> Source, Git history, lockfiles, .env and uncommitted work never move.

**4/**
> Then it looks outside your projects: uv, npm and pnpm caches, Docker, Xcode data, AI models, agent logs.
>
> Caches are cleaned with each tool's own command. Docker: only unused images and build cache — containers and volumes are never touched.

**5/**
> On my Mac: 98 Docker images, 64 used by no container. About 17 GB Docker could remove.
>
> One evening of cleaning uv's cache and 52 unused images: 9 GB free → 29 GB free.

**6/**
> Local only, no account, signed and notarized by Apple. Native SwiftUI on macOS 26.
>
> Free forever. Pro is $7.99 once — one-click cleanup, caches and Docker, unlimited folders.
>
> https://branchspace.flemking.com

**Reply under 1/ right away** (keeps the link out of the first post, which X shows to more people):
> Download: https://branchspace.flemking.com — I'd love to hear what it finds on your Mac, and what else it should treat as rebuildable.

### Standalone post (for days you don't want a thread)
> Your agents clone. Your disk pays.
>
> BranchSpace finds dormant agent worktrees, package caches and unused Docker images on your Mac and gives the space back — Trash first, containers and volumes never touched.
>
> Free for macOS → https://branchspace.flemking.com

### Follow-ups for days 2–5 (one a day, no link unless asked)
1. > `docker system df -v` shows what every image really costs — its unique size, not the shared layers. Mine said 64 of 98 images were used by no container.
2. > `uv cache clean` sat there saying "cache in use". The culprit: six MCP servers started through uvx, some running for 11 hours. Quit them first — never `--force` a cache something is running from.
3. > Shipping a Mac app in 2026: Developer ID, notarization, a signed update feed, a $7.99 license through Lemon Squeezy. My very first notarization sat "In Progress" for over an hour — first submissions from a new account often do.
4. > The rule I built BranchSpace around: it never deletes a worktree. It moves node_modules and build output to the Trash after you've seen the list, and keeps a receipt so ⌘Z puts it all back.

---

## Reddit

Rules to follow everywhere: post from your own account as the maker, say you built it in the first lines, reply to
every comment for the first few hours, one subreddit per day, never the same text twice, and read the sidebar
rules the day you post (they change). Attach the hero video or screenshots where the subreddit allows media.

### r/macapps (read the sidebar first; if launches aren't allowed, use r/MacOSApps)

**Title:** `[Free] BranchSpace — reclaim disk space from dev worktrees, package caches and Docker (with Put Back)`

> Hi r/macapps — I'm the developer. BranchSpace is a native macOS app (macOS 26) for developers whose disks fill up with things they can rebuild.
>
> **What it does**
> - Finds every Git repository and worktree in the folders you choose and measures what each really occupies (clone-aware, so it doesn't count space APFS shares).
> - Clean Up gathers the rebuildable folders of idle worktrees — node_modules, build output, caches — into one review. Everything goes to the Trash with Put Back and a receipt. Source, Git history, lockfiles, .env files and uncommitted work are never touched.
> - Developer Data maps what tools keep outside your projects (uv/npm/pnpm/Homebrew caches, Docker, Xcode data, AI models) and cleans caches with each tool's own command. Docker: only unused images and build cache; containers and volumes are never removed.
>
> On my own Mac one scan found 27.6 GB rebuildable, and one evening of cleaning took free space from 9 GB to 29 GB.
>
> **Price:** free forever for finding and cleaning; Pro is a $7.99 one-time purchase (one-click cleanup, cache and Docker cleaning, unlimited folders). No account, no subscription, nothing leaves your Mac. Signed and notarized.
>
> https://branchspace.flemking.com — feedback very welcome, especially on what else it should treat as rebuildable.

### r/ClaudeAI — flair: **Built with Claude**

The flair requires: what you built, how you built it, screenshots or a demo, and at least one prompt you used.

**Title:** `My parallel agents filled my disk with worktrees, so I built a Mac app with Claude Code to clean up after them`

> **What I built:** BranchSpace, a native macOS app that finds the Git worktrees Claude Code, Cursor and Codex leave behind and gives back their rebuildable space — node_modules, build output, caches — after one review, to the Trash, with Put Back. It also cleans package caches (uv, npm, pnpm) and unused Docker images with each tool's own command.
>
> **Why:** my Mac ran out of disk space in the middle of a coding session. One scan found 27.6 GB rebuildable, 13.5 GB of it in 21 agent worktrees I hadn't touched in weeks.
>
> **How I built it:** almost entirely in Claude Code — SwiftUI on macOS 26, a Swift package per engine (scanner, safety rules, persistence, developer data), Swift Testing for ~300 tests. Claude also did the release plumbing: Developer ID signing, notarization, a signed update feed, the Lemon Squeezy license check. The part I cared most about was the safety model: it re-checks Git state and running processes right before anything moves, and never deletes a worktree.
>
> **A prompt I used** (typos and all):
> > "detect these folder by default on pro (~/.codex/worktrees) and test it locally to see if its working and espace is beeing liberated"
>
> That one turned into automatic scanning of every agent's worktree folder, plus a fix for how cleaned space is measured.
>
> **Screenshots:** [attach 03-worktrees-inspector and 04-review]
>
> Free for macOS: https://branchspace.flemking.com — Pro is $7.99 once. Happy to answer anything about the safety model or building a Mac app this way.

### r/cursor

**Title:** `Cursor worktrees ate my disk — built a free Mac app that hibernates the idle ones`

> I'm the developer, so take this as a maker post. With parallel agents every task gets its own worktree, and every worktree reinstalls node_modules. I found 13.5 GB sitting in 21 worktrees I hadn't opened in weeks.
>
> BranchSpace reads Git's own worktree list, so it finds agent worktrees wherever the tool put them, shows how long each has been idle, and moves only the rebuildable folders (node_modules, build output, caches) to the Trash after a review. Put Back is one click; your code, branches and uncommitted work never move.
>
> Free, macOS 26, local only: https://branchspace.flemking.com. What does your worktree folder look like after a busy week?

### r/docker — lead with the answer, not the app

**Title:** `Docker on a Mac eating disk space? What's actually safe to prune (and what isn't)`

> Short version, from cleaning up my own Mac (OrbStack):
>
> 1. `docker system df -v` shows what each image uniquely costs — shared layers aren't counted twice. Mine: 98 images, 64 used by no container.
> 2. Always safe: `docker builder prune` (unused build cache; add `-a` for all of it, at the cost of slower rebuilds).
> 3. Safe: `docker image prune` for dangling images; `docker image prune -a` for every image no container uses — they pull or rebuild when needed.
> 4. Careful: `docker system prune --volumes` deletes every unused volume, which is how local databases disappear.
> 5. An image with two tags won't delete by ID without `-f`; remove it by both names instead of forcing.
> 6. The Mac gets the space back once the VM disk shrinks — OrbStack and Docker Desktop do it on their own, usually within minutes.
>
> I turned this into a free Mac app (I built it — BranchSpace) that lists images with what each frees and only ever removes unused images and build cache, but the commands above are all you need. Longer write-up: https://branchspace.flemking.com/guides/docker-disk-space-mac/

### Comment template for existing threads (only where it truly answers the question)

> I hit exactly this. What worked for me: [the one relevant command or step from the guides]. I also built a free Mac app for it — it finds idle worktrees/caches and moves only rebuildable folders to the Trash after a review, with Put Back: https://branchspace.flemking.com (I'm the developer).

---

## Order of play

| Day | Post |
|---|---|
| Tue morning (US East) | X thread + pinned reply; Show HN from `LAUNCH_KIT.md` |
| Tue +2 h | r/macapps (or r/MacOSApps) |
| Wed | r/ClaudeAI (Built with Claude) |
| Thu | r/cursor |
| Fri | r/docker (guide-first) |
| Daily | One X follow-up; replies to people with disk-space problems |
