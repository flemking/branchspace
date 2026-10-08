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
  {
    slug: "docker-disk-space-mac",
    title: "Why Docker takes so much disk space on a Mac, and how to get it back safely",
    description: "Docker Desktop and OrbStack keep images, build cache, containers and volumes in a Linux virtual disk. Prune unused images and build cache with Docker's own commands; never prune volumes unless you mean it.",
    answer: "On macOS, Docker Desktop and OrbStack store everything inside a Linux virtual disk, so Finder can't show what's inside. Run docker system df to see images, containers, local volumes and build cache. Reclaim space with docker builder prune and docker image prune (add -a for every image no container uses). Avoid docker system prune --volumes: volumes hold databases and uploads.",
    updated: "2026-09-25",
    sections: [
      { heading: "Where the space goes", paragraphs: ["Docker on a Mac runs a small Linux virtual machine. Images, every layer of build cache, stopped containers and named volumes all live in that machine's disk file, which grows as you pull and build. Finder and most disk tools only see one large file, so the usual folder-size tools can't tell you what is inside it.", "docker system df gives the breakdown: how much each category uses and how much Docker considers reclaimable. docker system df -v lists every image with its unique size — what removing that image alone would free, since layers shared with other images stay."] },
      { heading: "What is safe to remove", paragraphs: ["Build cache is always safe: docker builder prune removes cache no build references, and docker builder prune -a removes all of it, at the cost of slower next builds. Dangling images (untagged leftovers of rebuilds) go with docker image prune. docker image prune -a removes every image no container uses; they pull or rebuild again when needed.", "Containers can hold changes made inside them, and volumes hold databases, uploads and other state. Remove those only deliberately, one at a time, knowing what is in them. docker system prune --volumes deletes every unused volume at once, which is how local databases disappear."] },
      { heading: "Why the Mac may not get the space back right away", paragraphs: ["Pruning frees space inside the virtual disk. The disk file then has to shrink before macOS sees the space again. OrbStack and current Docker Desktop versions hand freed space back automatically, usually within minutes; restarting the Docker engine forces it if free space doesn't move."] },
      { heading: "An example from a real Mac", paragraphs: ["On the BranchSpace developer's Mac in September 2026, docker system df -v listed 98 images, 64 of them used by no container, plus build cache nobody referenced — about 17 GB Docker could remove, while 43 containers and 66 volumes stayed untouched. Your numbers will differ.", "BranchSpace's Docker section reads the same report, shows what each unused image would free, and runs Docker's own image and build-cache commands after a review. It never removes containers or volumes and never forces Docker."] },
    ],
    related: [{href:"/features/developer-data-and-docker/",label:"Clean developer caches and Docker"},{href:"/guides/clear-developer-caches-mac/",label:"Clear npm, pnpm and uv caches"},{href:"/safety/",label:"What BranchSpace never touches"}],
  },
  {
    slug: "clear-developer-caches-mac",
    title: "How to clear npm, pnpm, uv and other developer caches on a Mac",
    description: "Package managers keep download caches outside your projects that can reach tens of gigabytes. Each tool has its own clean command; prefer the prune form, which keeps what projects still use.",
    answer: "Developer caches live outside your projects: ~/.npm, the pnpm store, ~/.cache/uv, Homebrew, Go, Cargo, Xcode's DerivedData and more. Clean each with its own command — npm cache verify, pnpm store prune, uv cache prune, brew cleanup, go clean -cache — and quit the tool first. Everything removed downloads again the next time a project needs it.",
    updated: "2026-09-25",
    sections: [
      { heading: "Why caches grow so large", paragraphs: ["Every package manager keeps a local copy of what it downloads so installs are fast and work offline. Nothing expires by default, so years of versions pile up. Python's uv, npm, pnpm, Homebrew, Go modules, Cargo, Gradle and CocoaPods each keep their own, and Xcode adds DerivedData, archives and device support files on top."] },
      { heading: "Use each tool's own command", paragraphs: ["Prefer the prune forms, which keep what current projects use: npm cache verify, pnpm store prune, uv cache prune, brew cleanup, and for simulators xcrun simctl delete unavailable — or, for whole runtimes of 8 GB and more, xcrun simctl runtime list then xcrun simctl runtime delete <identifier> for the ones you no longer use. The full clean forms remove everything: npm cache clean --force, uv cache clean, yarn cache clean, bun pm cache rm, python3 -m pip cache purge, go clean -cache (and -modcache for downloaded modules), brew cleanup --prune=all.", "Deleting the folders by hand works too, but the tool's own command knows its layout, respects its locks and won't leave a half-deleted store behind."] },
      { heading: "Quit the tool first", paragraphs: ["A running tool can hold a cache lock: uv cache clean waits for any uv process — including editors and MCP servers started through uvx — to finish. Quit or stop them, then clean. These deletions are permanent rather than going to the Trash, which is fine for caches: they download again on the next install."] },
      { heading: "Measure what actually comes back", paragraphs: ["Some tools clone files with APFS instead of copying them, so a cache can look larger than what deleting it frees. On the BranchSpace developer's Mac in September 2026, uv's cache took 15 GB on disk but only about 6 GB of it was freeable. Your numbers will differ.", "BranchSpace's Developer Data section measures every cache this way — clone-aware — shows the exact command for each, runs it after a review with the tool's in-use check, and records what actually came back."] },
    ],
    related: [{href:"/features/developer-data-and-docker/",label:"Clean developer caches and Docker"},{href:"/guides/docker-disk-space-mac/",label:"Reclaim Docker disk space"},{href:"/guides/clean-node-modules-safely/",label:"Clean node_modules safely"}],
  },
] as const;

export const guideBySlug = (slug: string) => guides.find((guide) => guide.slug === slug);
