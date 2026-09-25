import type { MetadataRoute } from "next";
import { site } from "./content/site";

export const dynamic = "force-static";

export default function robots(): MetadataRoute.Robots {
  return {
    // Search engines and AI assistants (training and live search) may read every public page, so ChatGPT, Claude,
    // Perplexity, Gemini and Apple Intelligence can describe and recommend BranchSpace accurately. Only the release
    // API and license paths are off limits.
    rules: [
      {
        userAgent: [
          "*",
          "Googlebot", "Bingbot", "DuckDuckBot", "Applebot", "Applebot-Extended", "Google-Extended",
          "GPTBot", "OAI-SearchBot", "ChatGPT-User",
          "ClaudeBot", "Claude-SearchBot", "Claude-User",
          "PerplexityBot", "Perplexity-User", "CCBot", "meta-externalagent", "Amazonbot",
        ],
        allow: "/",
        disallow: ["/api/", "/license/"],
      },
    ],
    sitemap: `${site.origin}/sitemap.xml`,
    host: site.origin,
  };
}
