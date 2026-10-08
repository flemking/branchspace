import { isProOnSale } from "./site";

export const navItems = [
  { href: "#how-it-works", label: "How it works" },
  { href: "#safety", label: "Safety" },
  { href: "#developer-data", label: "Caches & Docker" },
  { href: "#pricing", label: "Pricing" },
  { href: "#faq", label: "FAQ" },
] as const;

export const trustPoints = [
  ["Local by design", "Projects and filenames never leave this Mac."],
  ["Source stays safe", "Git history, branches, lockfiles, and environment files remain protected."],
  ["Every action explained", "See what changes, why it is safe, and how to wake a project."],
] as const;

export const lifecycle = [
  ["01", "Scan", "Choose a project root. BranchSpace stays inside the boundary you set."],
  ["02", "Understand", "See repositories, worktrees, package managers, activity, and honest disk usage."],
  ["03", "Review", "Inspect every rebuildable path, safety reason, and uncertainty before action."],
  ["04", "Hibernate", "Remove only approved generated data while source and Git remain untouched."],
  ["05", "Restore", "Wake the environment later with visible, lockfile-compatible commands."],
] as const;

export const protectedItems = [
  "Source code",
  "Git history and branches",
  "Lockfiles",
  "Environment files",
  "Project configuration",
] as const;

export const generatedItems = [
  "node_modules",
  "Framework caches",
  "Build outputs",
  "Temporary artifacts",
] as const;

export const faqItems = [
  [
    "Is BranchSpace safe to open?",
    "Yes. BranchSpace is signed with an Apple Developer ID and notarized by Apple, so macOS opens it like any other app, and every update is verified before it installs. It never sends anything about your projects off your Mac.",
  ],
  [
    "Does it work with Claude Code, Cursor and Codex worktrees?",
    "Yes. BranchSpace reads Git's own worktree list, so every checkout an agent creates appears by branch, with how long it has been idle and how much of it is rebuildable — wherever the agent put it.",
  ],
  [
    "Can it clean npm, uv and Docker too?",
    "Yes. Developer Data maps what tools keep outside your projects — package caches, Xcode data, AI models, agent logs, toolchains and Docker — and cleans caches with the tool's own command, such as uv cache prune or docker builder prune, moves old build data like DerivedData or agent recordings to the Trash with Put Back, and deletes simulator runtimes no simulator uses, keeping what's in use first. Nothing runs while the tool is open. Docker containers and volumes are never removed.",
  ],
  [
    "How do I send feedback or get help?",
    "Email jb@webxify.com, or choose Help → Send Feedback… in the app, which opens a draft with your BranchSpace and macOS versions filled in. Bug reports, ideas and questions all go there, and you'll get a reply from the developer.",
  ],
  [
    "Does BranchSpace delete source code?",
    "No. Source code, Git history, branches, lockfiles, environment files, and project configuration are protected by immutable safety rules.",
  ],
  [
    "Does it upload my projects or filenames?",
    "No. Core scanning and analysis run locally and offline. BranchSpace does not require an account or upload project data or filenames.",
  ],
  [
    "Why can the recoverable estimate differ from folder size?",
    "Logical size is not always immediately reclaimable space. BranchSpace accounts conservatively for allocated blocks, hard links, shared pnpm stores, Trash behavior, and APFS uncertainty.",
  ],
  [
    "How do I use a hibernated project again?",
    "BranchSpace records a wake plan. You can preview the package-manager command, run it with scripts disabled by default, follow logs, or copy the command into Terminal.",
  ],
  [
    "Is Pro a subscription?",
    isProOnSale
      ? "No. BranchSpace Pro is a $7.99 one-time purchase that includes every 1.x update. Each license key activates one Mac; to move it, deactivate it in Settings → License and activate it on the new Mac. $7.99 is the early-adopter price and may go up later; everyone who buys now keeps every 1.x update. The free version stays free forever."
      : "No. BranchSpace Pro will be a $7.99 one-time purchase that includes every 1.x update. The free version stays free forever, and during early access every feature is free.",
  ],
  [
    "What does BranchSpace send over the network?",
    "Nothing about your projects — ever. BranchSpace only goes online to check branchspace.flemking.com for updates and, if you buy Pro, to activate your license key and re-check it about once a month. Scanning, cleanup and restore all work offline.",
  ],
] as const;
