export const site = {
  name: "BranchSpace",
  origin: "https://branchspace.flemking.com",
  title: "BranchSpace — The free, open source Mac cleaner for developers",
  description:
    "BranchSpace watches your Mac’s disk in the background and gives back the space caches, Docker, old builds and idle Git worktrees take. Free and open source.",
  /** The DMG of the latest release, served next to the site. */
  download: "https://branchspace.flemking.com/download/BranchSpace.dmg",
  /** The public repository. Deploy a page that links it only once the repository is public. */
  repo: "https://github.com/flemking/branchspace",
  license: "MIT",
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

export const canonicalUrl = (path = "/") =>
  new URL(path.replace(/^\/?/, "/"), site.origin).toString();
