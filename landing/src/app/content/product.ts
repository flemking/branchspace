import { site } from "./site";

export const navItems = [
  { href: "#how-it-works", label: "How it works" },
  { href: "#safety", label: "Safety" },
  { href: "#developer-data", label: "Caches & Docker" },
  { href: "#open-source", label: "Open source" },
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
    "Yes. Developer Data maps what tools keep outside your projects — package caches, Xcode data, AI models, agent logs, toolchains and Docker — and cleans caches with the tool's own command, such as uv cache prune or docker builder prune, moves old build data like DerivedData or agent recordings to the Trash with Put Back, and deletes simulator runtimes no simulator uses, keeping what's in use first. A tool that is running is left alone, and you are told which one and how much it holds back. Docker containers are never removed, and volumes are never selected for you.",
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
    "Is it really free?",
    `Yes. Every feature is free, with no account and no paid version. BranchSpace is open source under the ${site.license} license, so you can read it, build it yourself, change it and share it.`,
  ],
  [
    "Does it run in the background?",
    "Yes, if you want it to. Choose Keep It Running and BranchSpace opens at login, stays in the menu bar, warns you before the disk fills and prunes caches on Sundays while your Mac is idle. The weekly clean runs only each tool’s own prune, never touches your files, and can be switched off in Settings.",
  ],
  [
    "Why did it free less than another cleaner promises?",
    "BranchSpace counts only what a click will really give back. What an open app is using, what only a full wipe would remove, and what sits in the Trash until you empty it are listed separately. After a cleanup it shows what is still there and why.",
  ],
  [
    "What does BranchSpace send over the network?",
    "Nothing about your projects — ever. BranchSpace only goes online to check branchspace.flemking.com for updates, which you can turn off in Settings. Scanning and restore work offline. The code is public, so you can check.",
  ],
] as const;
