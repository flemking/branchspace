// Copy and data for the homepage. Every number here is either measured on a real Mac (and labeled so) or quoted from a
// linked public source. Never add a figure that isn't one of those.

export const hero = {
  kicker: "Free and open source, for developers’ Macs",
  titleLines: ["Your agents clone.", "Your disk pays."],
  promise: "The Mac cleaner that knows what a developer’s disk is full of.",
  subtitle:
    "BranchSpace watches your disk in the background and gives back what caches, Docker, old builds and idle worktrees take. Then it tells you what it freed, what it left, and why.",
  meta: ["Every feature free", "Open source, MIT", "macOS 26 or later"],
} as const;

/** Sourced, public numbers about the problem. Quote exactly; keep the link. */
export const problemStats = [
  {
    value: 140,
    unit: "GB",
    label: "of agent worktrees in one week",
    detail: "A Cursor user's disk after 22+ automatic worktrees.",
    source: "Cursor forum",
    href: "https://forum.cursor.com/t/windows-request-to-disable-automatic-worktree-creation-critical-disk-space-issue/146189",
  },
  {
    value: 99,
    unit: "GB",
    label: "from 76 worktrees × 1.3 GB",
    detail: "Every worktree reinstalled node_modules until the disk hit 100%.",
    source: "GitHub issue",
    href: "https://github.com/kontourai/station/issues/516",
  },
  {
    value: 18.9,
    unit: "GiB",
    label: "in a single Next.js cache",
    detail: "One build cache, quietly growing with no limit.",
    source: "Claire Vo",
    href: "https://clairevo.com/ai-workflows/clean-up-development-caches",
  },
] as const;

export const steps = [
  {
    id: "scan",
    title: "Scan",
    headline: "It checks the whole Mac.",
    body: "BranchSpace looks through your home folder, finds every Git repository and worktree, and measures what each one really occupies. Caches, Docker, apps and the rest of the disk are measured too, sizes only. Rather keep it to a few folders? Choose them instead.",
    image: "/app/01-scanning.webp",
    alt: "My Mac during a scan: a ring of what fills the disk, what is safe to clean, and live scan progress in the toolbar",
  },
  {
    id: "review",
    title: "Review",
    headline: "One click. One honest review.",
    body: "Clean Up gathers every dormant worktree's rebuildable folders into a single review that answers what changes, why it's safe, what stays untouched, and how to restore.",
    image: "/app/04-review.webp",
    alt: "The cleanup review sheet listing 18 GB across 13 worktrees and why it is safe",
  },
  {
    id: "reclaim",
    title: "Reclaim",
    headline: "Space back in seconds.",
    body: "Approved folders move to the Trash — never deleted outright. The numbers settle, and your source, Git history and uncommitted work never move.",
    image: "/app/05-reclaimed.webp",
    alt: "Projects after a cleanup, with a notice saying 18 GB moved to the Trash and a Put Back button",
  },
  {
    id: "restore",
    title: "Put Back",
    headline: "Changed your mind? ⌘Z.",
    body: "Every cleanup keeps a receipt. Put the folders back exactly where they were, or reinstall dependencies from the lockfile with one copied command.",
    image: "/app/06-activity.webp",
    alt: "Activity listing cleanup receipts, with Put Back and a reinstall command for the selected one",
  },
] as const;

export const trustQuestions = [
  ["What changes", "Only rebuildable folders — dependencies, build output, caches — each with its size and reason."],
  ["Why it's safe", "Git state and running processes are checked again right before anything moves."],
  ["What stays untouched", "Source, Git history, branches, lockfiles, environment files, and uncommitted work."],
  ["How to restore", "Put Back from the Trash, or reinstall from the lockfile with scripts disabled."],
] as const;

export const protectedItems = [
  "Source code",
  "Git history and branches",
  "Lockfiles",
  "Environment files",
  "Project configuration",
  "Uncommitted work",
] as const;

/** Real agent-style branch names, as they appear in the app. */
export const agentBranches = [
  "claude/checkout-redesign",
  "cursor/tailwind-v4-upgrade",
  "codex/i18n-date-formats",
  "claude/fix-cart-race",
  "cursor/button-tokens",
  "codex/openapi-types",
  "claude/chart-perf",
  "claude/pagination-cursor",
  "feature/offline-sync",
  "claude/export-csv",
] as const;

/** Measured on the founder's Mac with a read-only scan of the home folder, September 2026. */
export const realScan = {
  caption: "One read-only scan of a real home folder, September 2026. Your numbers will differ.",
  stats: [
    { value: 27.6, unit: "GB", label: "rebuildable", note: "37% of everything measured" },
    { value: 13.5, unit: "GB", label: "in dormant worktrees", note: "across 21 worktrees" },
    { value: 90, unit: "", label: "repositories", note: "130 checkouts measured" },
    { value: 3, unit: "min", label: "to scan it all", note: "~/Library skipped by design" },
  ],
} as const;

/** Tool guarantees, per the tools' own docs and public issues (see the brief). Keep it fair. */
export const comparison = {
  columns: ["BranchSpace", "npkill", "Agent auto-cleanup"],
  rows: [
    ["Understands Git worktrees", true, false, true],
    ["Removes only rebuildable data", true, true, false],
    ["You choose before anything changes", true, true, false],
    ["Uncommitted work never touched", true, true, false],
    ["Trash first, Put Back anytime", true, false, false],
    ["Receipts and restore commands", true, false, false],
  ] as (readonly [string, boolean, boolean, boolean])[],
} as const;

/**
 * Developer Data and Docker, measured on the founder's Mac with BranchSpace 0.11, 24 September 2026. The categories
 * are what the map said could come back; the Docker rows are what Docker reported before cleaning; the free-space
 * figures were read from macOS before and after that evening's cleanup. Your numbers will differ.
 */
export const developerData = {
  total: 46.2,
  categories: [
    { label: "Docker", value: 16.98, how: "unused images and build cache", tone: "violet" },
    { label: "Package caches", value: 9.83, how: "uv, npm, pnpm, Go, Cargo…", tone: "blue" },
    { label: "AI agent data", value: 7.91, how: "old Codex and Claude sessions", tone: "teal" },
    { label: "AI models", value: 5.51, how: "Hugging Face, Whisper, Ollama", tone: "amber" },
    { label: "Toolchains", value: 3.28, how: "Node, Python and Rust versions", tone: "cyan" },
    { label: "Test browsers", value: 2.28, how: "old Playwright revisions", tone: "gray" },
  ],
  docker: [
    { label: "Unused images", detail: "64 of 98", value: "11.28 GB", removable: true },
    { label: "Unused build cache", detail: "299 entries", value: "5.69 GB", removable: true },
    { label: "Containers", detail: "43, 26 running", value: "Never removed", removable: false },
    { label: "Volumes", detail: "66 · 3.26 GB", value: "Never selected for you", removable: false },
  ],
  freeBefore: 9,
  freeAfter: 29,
  proof: "Free space on our Mac, before and after one evening of cleaning uv’s cache and 52 unused Docker images.",
  caption: "Measured on the founder's Mac with BranchSpace 0.11, September 2026. Your numbers will differ.",
  principles: [
    "Keeps what’s in use first",
    "Waits while the tool is open",
    "Each tool’s own command",
    "A receipt for every run",
  ],
} as const;

/** What BranchSpace does without being asked, and what it does when something is in the way. Every line ships in the app. */
export const byItself = [
  ["Stays in the menu bar", "Opens at login if you say yes, and keeps watching after you close the window."],
  ["Warns you early", "Tells you before the disk fills, with how long it will last at the current rate."],
  ["Cleans on Sundays", "Prunes caches with each tool’s own command while your Mac is idle. You can turn it off."],
  ["Says what’s in the way", "“1.6 GB more once Chrome isn’t running”, with a button to quit it. No silent gaps."],
] as const;
