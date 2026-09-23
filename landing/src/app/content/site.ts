export const site = {
  name: "BranchSpace",
  origin: "https://branchspace.flemking.com",
  title: "BranchSpace — Hibernate worktrees. Reclaim developer storage.",
  description:
    "BranchSpace is the local-first storage lifecycle manager for Git worktrees and developer projects on macOS.",
  /** The DMG of the latest release, served next to the site. */
  download: "https://branchspace.flemking.com/download/BranchSpace.dmg",
  platform: "macOS 26 or later",
} as const;

export const productEditions = {
  basic: {
    name: "BranchSpace Basic",
    price: 0,
    currency: "USD",
    summary: "Free forever. No account.",
  },
  pro: {
    name: "BranchSpace Pro",
    price: 7.99,
    currency: "USD",
    summary: "One payment. Every 1.x update. No subscription.",
  },
} as const;

export const canonicalUrl = (path = "/") =>
  new URL(path.replace(/^\/?/, "/"), site.origin).toString();
