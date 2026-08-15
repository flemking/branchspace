export type Guide = {
  slug: string;
  title: string;
  description: string;
  answer: string;
  updated: string;
  sections: readonly { heading: string; paragraphs: readonly string[] }[];
  related: readonly { href: string; label: string }[];
};

export const guides: readonly Guide[] = [
  {
    slug: "git-worktree-disk-space",
    title: "Why Git worktrees use so much disk space",
    description: "Git shares repository history across linked worktrees, but dependencies, build outputs, and framework caches inside each worktree can still consume separate disk space.",
    answer: "Git worktrees avoid duplicating most Git history, but each checked-out working directory can contain its own node_modules, build outputs, framework caches, and temporary agent artifacts. Those generated environments usually create the largest storage cost.",
    updated: "2026-08-15",
    sections: [
      { heading: "What Git shares", paragraphs: ["Linked worktrees reference the same repository metadata instead of cloning the full object database for every branch. That makes worktrees substantially lighter than unrelated clones before dependencies and build tools run."] },
      { heading: "What each worktree can duplicate", paragraphs: ["Package installs create worktree-local dependency trees. Frameworks then add caches and build outputs. AI coding agents may also create temporary workspaces or logs. Across several branches, the rebuildable data can outweigh the source many times over."] },
      { heading: "How to recover space safely", paragraphs: ["First identify which worktrees are inactive and whether a terminal, editor, or development server is using them. Review only generated paths. Preserve source, Git metadata, branches, lockfiles, environment files, and configuration. Record the package-manager command needed to restore the environment."] },
      { heading: "Measure allocated space, not only folder size", paragraphs: ["A displayed folder size can include hard-linked or shared data that will not all become free after deletion. Use a conservative allocated-size estimate and explain APFS or package-store uncertainty rather than promising the logical total."] },
    ],
    related: [{href:"/features/worktree-hibernation/",label:"Hibernate an inactive worktree"},{href:"/features/developer-storage-analysis/",label:"Understand storage calculations"},{href:"/safety/",label:"BranchSpace safety model"}],
  },
  {
    slug: "clean-node-modules-safely",
    title: "How to clean node_modules safely",
    description: "You can remove node_modules when a valid lockfile and package-manager configuration remain, but first stop active tools and preserve the files needed for a deterministic reinstall.",
    answer: "To clean node_modules safely, keep source code, the matching lockfile, package.json, package-manager configuration, and required environment files. Stop active development processes, remove only the dependency directory, and record the matching npm, pnpm, Yarn, or Bun restore command.",
    updated: "2026-08-15",
    sections: [
      { heading: "Protect the rebuild recipe", paragraphs: ["The dependency directory is generated. The lockfile and package-manager configuration are the recipe that recreates it. Never treat package-lock.json, pnpm-lock.yaml, yarn.lock, bun.lock, package.json, workspace files, or registry configuration as cleanup targets."] },
      { heading: "Check for active use", paragraphs: ["A terminal, editor task, language server, test runner, or development server may be reading the dependency tree. Stop or exclude an active project before cleanup to avoid failures and confusing partial state."] },
      { heading: "Use the matching restore command", paragraphs: ["Choose the package manager from the lockfile and project configuration. Preview the command before running it. For a cautious automated Wake, disable lifecycle scripts by default and require explicit opt-in when the project depends on them."] },
      { heading: "Understand Trash behavior", paragraphs: ["Moving node_modules to macOS Trash is reversible, but the disk space is generally not available until Trash is emptied. Permanent deletion should require a separate, explicit confirmation."] },
    ],
    related: [{href:"/safety/",label:"What BranchSpace never touches"},{href:"/features/worktree-hibernation/",label:"Review the hibernation workflow"},{href:"/guides/pnpm-hard-links-disk-usage/",label:"Special considerations for pnpm"}],
  },
  {
    slug: "pnpm-hard-links-disk-usage",
    title: "pnpm hard links and honest disk-usage estimates",
    description: "pnpm reduces duplication through a content-addressable store and linked package files, so logical project size can overstate the space that deleting one node_modules directory will recover.",
    answer: "pnpm projects can report a large logical node_modules size while sharing package content through the pnpm store. Deleting one project may therefore recover less space than its apparent folder size. Honest analysis deduplicates linked files and keeps shared-store effects visible.",
    updated: "2026-08-15",
    sections: [
      { heading: "Why logical totals can mislead", paragraphs: ["A logical-size scan adds file lengths as though every path owns separate content. Hard links can make multiple paths reference the same underlying file data, so summing paths can double-count storage."] },
      { heading: "Allocated size is a better starting point", paragraphs: ["Allocated blocks describe physical disk use more closely, but a single project still may not own every referenced block. A conservative reclaimable estimate tracks file identity and avoids counting the same linked allocation repeatedly."] },
      { heading: "Do not clean the shared store by accident", paragraphs: ["A project cleanup boundary should remain inside the selected project. The global pnpm store can serve many projects and should not become an implicit cleanup target. Shared-store maintenance is a separate, package-manager-aware operation."] },
      { heading: "How BranchSpace communicates uncertainty", paragraphs: ["BranchSpace separates logical size, allocated size, and estimated reclaimable space. When hard links or APFS behavior prevent certainty, the interface explains that uncertainty instead of presenting an inflated recovery promise."] },
    ],
    related: [{href:"/features/developer-storage-analysis/",label:"Developer storage analysis"},{href:"/guides/clean-node-modules-safely/",label:"Clean dependencies safely"},{href:"/privacy/",label:"How local scanning works"}],
  },
  {
    slug: "hibernate-ai-agent-workspaces",
    title: "How to hibernate inactive AI coding-agent workspaces",
    description: "AI coding agents can create parallel worktrees and full dependency environments. Hibernate an inactive workspace only after checking source activity, Git state, agent markers, and active processes.",
    answer: "An AI agent workspace is safe to hibernate when its source changes are preserved, its Git state is understood, no terminal or development server is using it, and only rebuildable dependencies, caches, outputs, and temporary artifacts are selected for cleanup.",
    updated: "2026-08-15",
    sections: [
      { heading: "Treat agent workspaces as real development environments", paragraphs: ["Codex, Cursor, Claude, Aider, Windsurf, Continue, and other tools can create or use worktrees that contain uncommitted work. The presence of an agent marker is context for a recommendation, never permission to delete files."] },
      { heading: "Combine activity signals", paragraphs: ["Check recent source modifications, commits, branch merge state, dirty-tree state, running processes, open terminals, and development servers. A long-idle dependency directory can be rebuildable even when the source branch must remain protected."] },
      { heading: "Review the exact generated paths", paragraphs: ["Keep source, Git history, branches, lockfiles, environment files, and configuration. Review node_modules, framework caches, build outputs, and known temporary artifacts individually before action."] },
      { heading: "Keep a wake plan", paragraphs: ["Record the project path, package manager, lockfile, and restore command before hibernation. When the workspace becomes relevant again, preview and run that command with visible progress instead of silently executing scripts."] },
    ],
    related: [{href:"/features/worktree-hibernation/",label:"Worktree hibernation"},{href:"/safety/",label:"Immutable safety boundaries"},{href:"/guides/git-worktree-disk-space/",label:"Why worktrees use disk space"}],
  },
] as const;

export const guideBySlug = (slug: string) => guides.find((guide) => guide.slug === slug);
