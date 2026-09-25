export const site = {
  name: "BranchSpace",
  origin: "https://branchspace.flemking.com",
  title: "BranchSpace — Hibernate worktrees. Reclaim developer storage.",
  description:
    "BranchSpace is the local-first storage lifecycle manager for Git worktrees and developer projects on macOS.",
  /** The DMG of the latest release, served next to the site. */
  download: "https://branchspace.flemking.com/download/BranchSpace.dmg",
  platform: "macOS 26 or later",
  /** Where feedback and support email goes; the app's Help → Send Feedback… uses the same address. */
  feedbackEmail: "jb@webxify.com",
  feedback: "mailto:jb@webxify.com?subject=BranchSpace%20feedback",
  maker: { name: "Webxify", url: "https://webxify.com" },
} as const;

/**
 * Cloudflare Web Analytics site token (Cloudflare → Analytics & Logs → Web Analytics). Empty = no analytics script,
 * and the privacy page doesn't mention it. Cookieless and without personal data; the app never sends any of it.
 */
export const webAnalyticsToken: string = "0d678bf571ef4d6884d0640bc0624c49";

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
