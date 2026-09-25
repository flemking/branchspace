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

/**
 * The Lemon Squeezy checkout for BranchSpace Pro. Empty while Pro isn't on sale: the site then says "early access —
 * every feature is free until Pro launches". Set it (and the store IDs in the app's Info.plist) to go live.
 */
export const checkoutURL: string = "https://webxify.lemonsqueezy.com/checkout/buy/d82a479f-4b36-49c3-9f2a-8f80012dda7c";
export const isProOnSale = checkoutURL.length > 0;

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
