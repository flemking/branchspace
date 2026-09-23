import test from "node:test";
import assert from "node:assert/strict";
import { access, readFile } from "node:fs/promises";

const read = (path) => readFile(new URL(path, import.meta.url), "utf8");
const [site, layout, schema, robots, sitemap, guides, llms] = await Promise.all([
  read("../src/app/content/site.ts"), read("../src/app/layout.tsx"), read("../src/app/lib/structured-data.ts"),
  read("../src/app/robots.ts"), read("../src/app/sitemap.ts"), read("../src/app/content/guides.ts"), read("../public/llms.txt"),
]);

test("canonical product facts stay factual and consistent", () => {
  assert.match(site, /https:\/\/branchspace\.flemking\.com/);
  assert.match(site, /price: 29/);
  assert.match(site, /Apache-2\.0/);
  assert.match(layout, /metadataBase/);
  assert.doesNotMatch(schema, /aggregateRating|reviewCount|ratingValue/);
});

test("structured data and crawler surfaces describe the public product", () => {
  for (const type of ["Organization", "WebSite", "SoftwareApplication", "FAQPage", "BreadcrumbList"]) assert.match(schema, new RegExp(type));
  assert.match(robots, /OAI-SearchBot/);
  assert.match(robots, /GPTBot/);
  assert.match(sitemap, /guides\.map/);
  assert.match(llms, /Canonical resources/);
});

test("all focused routes and guides are present", async () => {
  for (const route of ["features/worktree-hibernation", "features/developer-storage-analysis", "safety", "privacy", "open-source", "pricing", "guides"]) await access(new URL(`../src/app/${route}/page.tsx`, import.meta.url));
  for (const slug of ["git-worktree-disk-space", "clean-node-modules-safely", "pnpm-hard-links-disk-usage", "hibernate-ai-agent-workspaces"]) assert.match(guides, new RegExp(slug));
  assert.match(guides, /updated: "2026-08-15"/);
});
