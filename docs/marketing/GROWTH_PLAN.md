# BranchSpace growth plan — first 30 days after 1.0

Goal: real people downloading, using and paying for BranchSpace, measured weekly. Ready-made copy for launch day is
in `LAUNCH_KIT.md`; this file is the rhythm after it.

## Positioning (use the same words everywhere)

- **One line:** "BranchSpace gives developers their disk space back — dormant agent worktrees, package caches and
  Docker, cleaned safely."
- **Always say "BranchSpace for Mac"** at least once per post. "Branchspace" is also a London airline-software company
  (branchspace.com) that owns brand searches for the bare name; pairing the name with "Mac", "worktrees" or "disk
  space" is how people (and AI assistants) find us instead.
- **Proof, not adjectives:** our own numbers, labelled as ours (27.6 GB rebuildable, 13.5 GB in 21 dormant worktrees,
  ~17 GB of unused Docker images and build cache, 9 GB → 29 GB free in one evening).
- **The competitor to know:** Worktree Cleaner (free, open source, worktrees only). Our difference: Trash-first with
  Put Back and receipts, rebuildable folders only (not whole worktrees), plus caches and Docker.

## Week 1 — launch

| Day | Where | What |
|---|---|---|
| Tue | Hacker News | Show HN (text in LAUNCH_KIT). Stay 3 hours; answer everything. |
| Tue +1h | X | Launch thread with the hero video; pin it. |
| Tue +2h | r/macapps | Video post, maker flair. |
| Wed | r/ClaudeAI | "My parallel agents filled my disk…" story post. |
| Thu | r/cursor | Same story, Cursor angle (worktrees per task). |
| Fri | r/docker or r/orbstack | Only as a genuinely useful guide: the Docker disk-space guide, app mentioned last. |
| Sat–Sun | Product Hunt | Schedule for 00:01 PT; ask 5–10 people you know to try it that day (never ask for upvotes). |

## Weeks 2–4 — steady rhythm (about 30 minutes a day)

**X, 4 posts a week + daily replies.** Rotate four kinds of post:
1. *Numbers* — a real before/after (yours, then users' with permission): "9 GB → 29 GB free in one evening."
2. *Tips* — one command from the guides: "`docker system df -v` shows what each image really costs." No link needed.
3. *Build in public* — notarization, pricing at $7.99, a bug a user found, what's next (scheduled scans).
4. *Release notes* — every update, with a 10-second screen recording.

Spend most of the time **replying**: search X daily for "worktree" + "disk", "node_modules" + "space", "Docker" +
"disk" + "Mac", "System Data" + "Mac", and Claude Code / Cursor / Codex users complaining about disk space. Help first;
mention BranchSpace only when it genuinely solves their exact problem.

**Reddit, 2–3 helpful comments a week, 1 post every ~2 weeks.** Reddit punishes promotion: keep at least 9 useful
comments for every 1 that mentions BranchSpace, always disclose you built it, never post the same text twice, and
read each subreddit's rules first. Good homes: r/macapps, r/ClaudeAI, r/cursor, r/ChatGPTCoding, r/webdev,
r/node, r/docker, r/MacOS, r/iOSProgramming (Xcode DerivedData angle).

**Directories, one per day until done:** AlternativeTo (alternative to CleanMyMac, DaisyDisk, npkill), MacUpdate,
Uneed, SaaSHub, Indie Hackers product page, Peerlist, Hacker News "Launch" follow-up if HN went well. Newsletters:
TLDR, iOS Dev Weekly, Changelog News, Console.dev.

## Automation — what to automate, and what never to

| Task | Automate? | How |
|---|---|---|
| Finding conversations to join | **Yes** | Free keyword alerts from F5Bot (Reddit, Hacker News, Lobsters) for "worktree disk", "node_modules space", "docker disk space mac", "uv cache", "system data mac developer". Optionally a daily Claude scheduled task that searches and drafts suggested replies for you to review. |
| Drafting posts | **Yes** | Once a week, Claude drafts the week's X posts from the changelog, analytics and new user stories; you edit in one sitting. |
| Scheduling X posts | **Yes** | Typefully or Buffer (both have free tiers) — queue the week's posts on Monday. |
| Posting on Reddit | **Never** | Automated or scheduled Reddit posting and comments break Reddit's spam rules and most subreddits' rules; accounts get shadow-banned and the domain can be banned sitewide. Always post by hand. |
| Auto-replies / DMs | **Never** | Looks like spam on both platforms and burns trust with exactly the developers you want. |
| Weekly numbers | **Yes** | Cloudflare Web Analytics (visits, referrers), Workers Logs (downloads vs updates), Lemon Squeezy (sales). Review every Monday. |

## Search and AI visibility (SEO / GEO)

Done in the site: clean titles and descriptions, canonical URLs, sitemap, structured data (software, offers, FAQ,
articles), `llms.txt`, all search and AI crawlers allowed, guides that answer real questions with exact commands.

Search engines (done 2026-09-25):
1. **Google Search Console** — `https://branchspace.flemking.com/` verified with a meta tag (keep it in
   `landing/src/app/layout.tsx`), sitemap submitted, homepage indexing requested. A new property can show the sitemap
   as "Couldn't fetch" until Google's first scheduled read; check again after a day or two.
2. **Bing Webmaster Tools** — verified with a meta tag, sitemap submitted, all 14 pages submitted for crawling. Bing's
   index feeds ChatGPT search and Copilot.
3. **IndexNow** — every `script/deploy_site.sh` run tells Bing and the other IndexNow engines which pages' text
   changed (`script/indexnow.py`; the key file `landing/public/8cca…fed1a.txt` must stay). New guides get crawled
   within hours instead of waiting for the next sitemap read.
4. **Backlinks** — every directory, newsletter and HN/PH mention is one. Ranking takes weeks to months; there is no
   shortcut, and paid link schemes get sites penalised.
5. **One new guide every week or two**, each answering one searched question ("Xcode DerivedData safe to delete",
   "Mac System Data too large developer", "Claude Code worktrees disk space", "Playwright browsers taking space").

## Weekly scorecard (every Monday)

Visits and top referrers · DMG downloads (Workers Logs `event=download`) · update downloads (`event=update`) · Pro
sales · feedback emails · one thing to fix from feedback. Double down on the channel that brought downloads, not
likes.
