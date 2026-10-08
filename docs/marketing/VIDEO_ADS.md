# BranchSpace 1.2 — seven video ads, built with Remotion

Seven short ads for 1.2 (Trash cleaning with Put Back, simulator runtimes, AI-tool data, "what grew"). The same rules apply as in
`MARKETING_PROMPT.md`. Write as the maker. Use no hype words. Only use numbers measured on our own Mac, and say so. Never show a Docker
image name, a client project name or the repository link. Pro is **$7.99 once**: never call it a subscription or a trial.

> **Numbers.** The figures below were read from this Mac on 2026-10-08 by a read-only scan of the 1.2 build: 14 GB free on a 494 GB disk;
> Antigravity browser recordings 14.8 GB; an unused iOS 26.4.1 runtime 8.5 GB (iOS 26.5 kept); Codex sessions older than 30 days 3.9 GB;
> Docker's safe prune 8.9 GB. **Run the real cleanup once and re-read every number before rendering.** Change them only in `claims.ts`
> (see "Remotion setup") so all seven ads stay in sync.

## Status (2026-10-08)

All seven are built in `marketing/video/` and render in every format below (15 files, about 2 minutes on this Mac):
`npm install`, then `npm run render-all` (the main format of each) or `node render-all.mjs --all`. Files land in
`marketing/video/out/` (git-ignored). Preview and edit with `npm run studio`.

The 1.2 screens (recordings inspector, Move to Trash, runtimes, Free space now) are drawn in Remotion from the app's real wording,
because no demo-workspace captures exist yet. Ads 3 and 5 use the existing demo screenshots. Swap in real captures once they exist.
The "Free 32.2 GB" and "46.2 GB free" in ad 1 are what Free space now would select on this Mac, not a measured result: run the
cleanup and update `claims.ts` before posting.

## The seven at a glance

| # | Name | Angle | Length | Formats | Where it runs |
|---|---|---|---|---|---|
| 1 | **Zero bytes** | Origin story: the disk filled up mid-session | 30 s | 9:16, 16:9 | X, YouTube Shorts, Reels, TikTok |
| 2 | **Where did 45 GB go?** | The audit: hidden folders shown as bars | 20 s | 9:16, 1:1 | Reels, TikTok, LinkedIn, X |
| 3 | **Your agents leave a mess** | AI coding agents: worktrees, sessions, recordings | 30 s | 16:9, 9:16 | X, r/ClaudeAI, r/cursor (video posts) |
| 4 | **8.5 GB per simulator** | iOS developers: runtimes hidden in /Library | 15 s | 9:16, 1:1 | Shorts, Reels, X, iOS dev communities |
| 5 | **Put Back** | Trust: nothing is lost, everything has a receipt | 30 s | 16:9, 1:1 | Product Hunt gallery, site, LinkedIn |
| 6 | **Docker, carefully** | Docker: unused only, never containers or volumes | 20 s | 16:9, 9:16 | r/docker (guide first), X, Shorts |
| 7 | **$7.99 once** | Offer: free warns, Pro frees, no subscription | 15 s | 9:16, 1:1, 16:9 | Retargeting, every platform's end slot |

Every ad has burned-in captions, because they autoplay without sound. Each one opens with a 2-second hook that reads without audio, and ends
on the same 3-second end card: app icon, "BranchSpace", "Free to find. $7.99 once to clean.", and branchspace.flemking.com.

---

## 1 · Zero bytes (30 s)

**Goal:** the story that made 1.1 and 1.2. It sells the warning (free) and Free space now (Pro).

| Time | Visual | On-screen text |
|---|---|---|
| 0–2 s | A full-width disk bar fills to red; the counter ticks to **0 bytes** | "My Mac hit 0 bytes mid-session." |
| 2–6 s | A fake terminal shows a build failing with "No space left on device", then a shake | "Build failed. Restart needed." |
| 6–11 s | Cut to the app: the low-disk banner slides in | "Now BranchSpace warns before it fills." |
| 11–20 s | The Free space now sheet; rows check in one by one; the total counts up | "One list. Everything worth freeing." |
| 20–26 s | The result screen: "Freed X · Y free now"; the disk bar drains back to green | "Freed {freedTotal}." |
| 26–30 s | End card | — |

**Remotion:** `DiskBar`, `TerminalLines`, `AppFrame` (Free space now screenshot with Ken Burns), `RowCheckIn`, `SizeCounter`, `EndCard`.
**Assets to capture:** Free space now sheet with 1.2 rows; the result screen. Both from the demo workspace (see "Captures needed").

## 2 · Where did 45 GB go? (20 s)

**Goal:** curiosity. Show the biggest hidden folders and make the viewer wonder about their own Mac.

| Time | Visual | On-screen text |
|---|---|---|
| 0–2 s | A question mark over a nearly full disk bar | "45 GB I couldn't find." |
| 2–14 s | Horizontal bars grow one by one, each labelled, largest first: simulator runtimes 17 GB · Antigravity recordings 14.8 GB · Docker 8.9 GB safe to prune · Codex sessions 3.9 GB · Playwright browsers 1.1 GB old revisions | "All of it outside my projects." |
| 14–17 s | The bars collapse into one "Found by BranchSpace" pill | "BranchSpace finds it. And says what's safe." |
| 17–20 s | End card | — |

**Remotion:** `BarRace` (data from `claims.ts`), `Pill`, `EndCard`. No app footage is needed, so this is the fastest ad to ship first.

## 3 · Your agents leave a mess (30 s)

**Goal:** the core audience: developers who use Claude Code, Cursor, Codex and Antigravity.

| Time | Visual | On-screen text |
|---|---|---|
| 0–2 s | Agent logos are not allowed; use text chips instead: "worktrees", "sessions", "recordings" pile up like tabs | "AI agents don't clean up after themselves." |
| 2–10 s | The worktrees inspector (existing `03-worktrees-inspector.png`): dormant worktree, rebuildable size | "Old worktrees, still holding node_modules." |
| 10–18 s | The Developer Data inspector for Antigravity recordings: an item list with "Goes" and "Kept · changed in the last 14 days" | "14.8 GB of browser screenshots." |
| 18–25 s | The Move to Trash review, then a toast "Moved … to the Trash · Put Back" | "Old ones go to the Trash. Put Back anytime." |
| 25–30 s | End card | — |

**Remotion:** `ChipPile`, `AppFrame` ×2, `Toast`, `EndCard`. **Copy check:** never name a tool as a partner. "Works with worktrees from
Claude Code, Cursor, Codex" is fine as plain text, but no logos.

## 4 · 8.5 GB per simulator (15 s)

**Goal:** iOS developers. One fact, one fix.

| Time | Visual | On-screen text |
|---|---|---|
| 0–2 s | The path `/Library/Developer/CoreSimulator` types itself | "Each iOS runtime: 8.5 GB." |
| 2–8 s | Two runtime cards: iOS 26.5 ("Newest · kept") and iOS 26.4.1 ("No simulator uses it") | "BranchSpace keeps the newest. Removes the rest." |
| 8–12 s | `xcrun simctl runtime delete …` runs; the card fades; the counter shows +8.5 GB | "Xcode downloads it again if you need it." |
| 12–15 s | End card | — |

**Remotion:** `Typewriter`, `RuntimeCard`, `TerminalLines`, `SizeCounter`, `EndCard`.

## 5 · Put Back (30 s)

**Goal:** remove the fear. Product Hunt gallery video and site hero alternative.

| Time | Visual | On-screen text |
|---|---|---|
| 0–3 s | A cursor hovers over a red "Delete" button, then crosses it out | "Cleanup apps delete. BranchSpace moves to the Trash." |
| 3–12 s | The review sheet (`04-review.png`): what changes, why it's safe, what stays, how to restore | "Every cleanup is reviewed first." |
| 12–20 s | Activity (`06-activity.png`): receipts list; click Put Back; the folder flies back into place | "Every cleanup has a receipt. Put Back anytime." |
| 20–26 s | A checklist builds: "Never source code · never .git · never .env · never Docker volumes" | "What it never touches." |
| 26–30 s | End card | — |

**Remotion:** `AppFrame`, `FlyBack` (an icon arcs from the Trash back to a folder), `Checklist`, `EndCard`.

## 6 · Docker, carefully (20 s)

**Goal:** r/docker and backend developers. Post it after the Docker guide, never as the opener.

| Time | Visual | On-screen text |
|---|---|---|
| 0–2 s | A Docker whale is not allowed; use a stack of grey image blocks, most of them dimmed | "Most of my Docker images were unused." |
| 2–10 s | Blocks split into "used by a container" (kept, outlined) and "unused" (glowing); build cache appears as dust | "Unused images and build cache only." |
| 10–16 s | Containers and volumes appear with a lock icon | "Containers and volumes: never touched." |
| 16–20 s | End card | — |

**Remotion:** `BlockStack`, `LockBadge`, `EndCard`. **Never** use the real Docker screen uncropped. Draw the blocks; don't screenshot them.

## 7 · $7.99 once (15 s)

**Goal:** a short offer, used as a retargeting ad and as the last slot in carousels.

| Time | Visual | On-screen text |
|---|---|---|
| 0–3 s | Two columns: "Free" (finds, measures, warns, reviewed cleanup) and "Pro" (one-click cleaning, Free space now, safe auto-prunes, Trash cleaning) | "Free to find. Pro to clean." |
| 3–9 s | A price tag drops: **$7.99 once**, with "No subscription. Every 1.x update." under it | "Early-adopter price." |
| 9–12 s | A Mac icon with "Signed and notarized by Apple · local only · no account" | — |
| 12–15 s | End card | — |

**Remotion:** `TwoColumns`, `PriceDrop`, `EndCard`. Keep "early-adopter price" wording; don't promise a date it goes up.

---

## Remotion setup

Keep it outside the Swift package and out of `landing/`: put it at `marketing/video/` with its own `package.json`. Rendered files go to
`marketing/video/out/` and are git-ignored. This Mac runs near full, so delete `node_modules` and `out/` after rendering.

```
marketing/video/
  src/
    Root.tsx            registers 7 ads × their formats (e.g. "Ad1-9x16", "Ad1-16x9")
    claims.ts           every number and string the ads show, one place to update
    theme.ts            colours from the app (BSColor accent, active, warning, danger), font, safe margins per format
    components/         DiskBar, SizeCounter, BarRace, AppFrame, TerminalLines, Typewriter, RowCheckIn, Toast,
                        RuntimeCard, BlockStack, LockBadge, Checklist, FlyBack, TwoColumns, PriceDrop, Caption, EndCard
    ads/                Ad1ZeroBytes.tsx … Ad7Price.tsx, each taking { format } and laying out for 9:16, 1:1 or 16:9
  public/               screenshots and icon copied from docs/marketing/media-kit
```

- **Formats:** 9:16 is 1080×1920, 1:1 is 1080×1080, 16:9 is 1920×1080; 30 fps. Keep captions inside each platform's safe zone: in 9:16, leave
  the top 220 px and bottom 380 px clear for app chrome.
- **One source of truth:** `claims.ts` holds every figure (`freedTotal`, `recordingsGB`, `runtimeGB`, `codexSessionsGB`, `dockerPruneGB`,
  `price`). Each figure carries a comment saying where and when it was measured.
- **Captions:** a `Caption` component with big type (64 px in 9:16), two lines at most, on screen for at least 1.2 s per line.
- **Audio:** one royalty-free track per ad at low volume, with no voice-over in v1. The ads must work muted.
- **Render:** `npx remotion render Ad1-9x16 out/ad1-zero-bytes-9x16.mp4`. Run a `render-all` script over every composition ID.
  Check each file against the platform limits: X wants 1920×1200 at most and 2 min 20 s; TikTok and Reels want 9:16, under 60 s.

## Captures needed (demo workspace, not this Mac)

These come from a demo workspace with a nearly full disk, so no real project or Docker image names show. `media-kit/README.md` explains why.

1. The Developer Data inspector for Antigravity recordings, showing both levels and the "What's inside" list (ad 3).
2. Simulator runtimes in the inspector: one kept, one to delete (ad 4).
3. Free space now with 1.2 rows: a trash row, the runtime row and Empty Trash ticked (ad 1).
4. The result screen: "Freed X · Y free now", and the "moved to the Trash" variant (ads 1 and 3).
5. The Move to Trash review sheet, and the toast with Put Back (ad 3).
6. A Developer Data row showing "+X this week" (optional, for a follow-up post about "what grew").

## Order to ship

1. **Ad 2** first. It needs no new captures and tests whether the hidden-folders hook works.
2. **Ad 7.** It is reused everywhere.
3. **Ads 4 and 6.** They are short, and each has a clear community.
4. **Ads 1, 3 and 5** once the demo captures exist.

Post each one natively on its platform rather than as a link. Reply to comments first, and never auto-reply. Note each ad's views and
site visits in `GROWTH_PLAN.md` after a week, then cut whatever doesn't get past 3 seconds of watch time.
