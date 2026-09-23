export const site = {
  name: "BranchSpace",
  origin: "https://branchspace.webxify.com",
  title: "BranchSpace — Hibernate worktrees. Reclaim developer storage.",
  description:
    "BranchSpace is the local-first storage lifecycle manager for Git worktrees and developer projects on macOS.",
  github: "https://github.com/webxify/branchspace",
  download: "https://github.com/webxify/branchspace/releases/latest",
  platform: "macOS 26 or later",
  license: "Apache-2.0",
} as const;

export const productEditions = {
  basic: {
    name: "BranchSpace Basic",
    price: 0,
    currency: "USD",
    summary: "Free forever and open source.",
  },
  pro: {
    name: "BranchSpace Pro",
    price: 29,
    currency: "USD",
    summary: "One payment. Own it forever. No recurring fees.",
  },
} as const;

export const canonicalUrl = (path = "/") =>
  new URL(path.replace(/^\/?/, "/"), site.origin).toString();
