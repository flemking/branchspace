import type { MetadataRoute } from "next";
import { guides } from "./content/guides";
import { canonicalUrl } from "./content/site";

export const dynamic = "force-static";

export default function sitemap(): MetadataRoute.Sitemap {
  const routes = ["/", "/features/worktree-hibernation/", "/features/developer-storage-analysis/", "/features/developer-data-and-docker/", "/safety/", "/privacy/", "/pricing/", "/guides/"];
  return [...routes, ...guides.map((guide) => `/guides/${guide.slug}/`)].map((path) => ({ url: canonicalUrl(path), changeFrequency: path === "/" ? "weekly" : "monthly", priority: path === "/" ? 1 : path.startsWith("/features/") ? .8 : .7 }));
}
