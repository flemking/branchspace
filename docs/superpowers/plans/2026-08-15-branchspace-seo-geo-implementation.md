# BranchSpace SEO and GEO Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make BranchSpace technically excellent for search engines and answer engines through crawlable factual content, clear entity signals, structured data, strong internal linking, and fast static pages—without fabricated authority signals or crawler-hostile rendering.

**Architecture:** Build a typed single source of truth for site identity and product facts, generate static metadata and JSON-LD per route, expose crawl controls and sitemaps through Next.js metadata routes, and publish focused product and guide pages using reusable server-rendered layouts. Treat GEO as excellent factual web publishing: direct answers, descriptive headings, explicit definitions, citations where required, and machine-readable relationships.

**Tech Stack:** Next.js 16 App Router metadata APIs, TypeScript, JSON-LD, static export, Node test runner, Playwright, Lighthouse, robots.txt, sitemap.xml, and llms.txt as an optional supplementary index.

---

## Task 1: Create a canonical site identity and factual metadata model

**Files:**
- Create: `landing/src/app/content/site.ts`
- Create: `landing/src/app/lib/metadata.ts`
- Create: `landing/tests/seo-geo.test.mjs`
- Modify: `landing/src/app/layout.tsx`

- [ ] **Step 1: Write the failing identity test**

Assert one canonical production origin (`https://branchspace.webxify.com`), product name, concise description, macOS platform, Basic/Pro editions, `$29` one-time Pro price, Apache-2.0 community license, privacy statement, GitHub URL, and no fabricated ratings or user counts.

- [ ] **Step 2: Run the test and confirm failure**

Run: `cd landing && node --test tests/seo-geo.test.mjs`

Expected: FAIL because the canonical content and metadata helpers do not exist.

- [ ] **Step 3: Build the immutable site model**

Export typed `site`, `productEditions`, and `social` values. Add helpers that produce title templates, descriptions, canonical URLs, Open Graph metadata, and Twitter metadata without duplicating strings across routes.

- [ ] **Step 4: Upgrade root metadata**

Set `metadataBase`, title template, canonical, application name, category, authors/creator/publisher where factual, Apple web app fields where appropriate, Open Graph, Twitter, icons, and format-detection policy.

- [ ] **Step 5: Verify metadata typing and source tests**

Run: `cd landing && node --test tests/seo-geo.test.mjs && npm run typecheck`

Expected: PASS.

- [ ] **Step 6: Commit the canonical identity**

Run: `git add landing/src/app/content/site.ts landing/src/app/lib/metadata.ts landing/src/app/layout.tsx landing/tests/seo-geo.test.mjs && git commit -m "feat(landing): centralize search metadata"`

## Task 2: Add trustworthy structured data

**Files:**
- Create: `landing/src/app/components/seo/JsonLd.tsx`
- Create: `landing/src/app/lib/structured-data.ts`
- Modify: `landing/src/app/page.tsx`
- Modify: `landing/tests/seo-geo.test.mjs`

- [ ] **Step 1: Add failing schema assertions**

Assert valid `Organization`, `WebSite`, and `SoftwareApplication` objects; Basic as a free offer; Pro as a USD 29 one-time offer; macOS as operating system; no aggregate rating; and escaped JSON output that cannot close the script tag.

- [ ] **Step 2: Run the focused test**

Run: `cd landing && node --test tests/seo-geo.test.mjs`

Expected: FAIL because schema helpers do not exist.

- [ ] **Step 3: Implement typed schema builders**

Return plain serializable objects from `structured-data.ts`. Describe BranchSpace as a developer storage lifecycle application and list only implemented or explicitly planned product features already stated on the page.

- [ ] **Step 4: Implement safe JSON-LD rendering**

Serialize with `<` escaped as `\u003c`, render `type="application/ld+json"`, and place schema near the relevant route content.

- [ ] **Step 5: Verify schemas and build**

Run: `cd landing && npm test && npm run typecheck && npm run build`

Expected: PASS; generated HTML includes the three root schema types.

- [ ] **Step 6: Commit structured data**

Run: `git add landing/src/app/components/seo landing/src/app/lib/structured-data.ts landing/src/app/page.tsx landing/tests/seo-geo.test.mjs && git commit -m "feat(landing): publish trustworthy product schema"`

## Task 3: Publish crawler controls, sitemap, social images, and AI-readable index

**Files:**
- Create: `landing/src/app/robots.ts`
- Create: `landing/src/app/sitemap.ts`
- Create: `landing/src/app/opengraph-image.tsx`
- Create: `landing/src/app/twitter-image.tsx`
- Create: `landing/src/app/llms.txt/route.ts`
- Modify: `landing/next.config.ts`
- Modify: `landing/tests/seo-geo.test.mjs`

- [ ] **Step 1: Add failing discovery-surface tests**

Assert that general crawlers and `OAI-SearchBot` can crawl public pages, `GPTBot` is disallowed, private or future service paths are excluded, sitemap routes are canonical, social images are descriptive, and llms.txt links only to public factual pages.

- [ ] **Step 2: Run the focused test**

Run: `cd landing && node --test tests/seo-geo.test.mjs`

Expected: FAIL because discovery routes do not exist.

- [ ] **Step 3: Implement robots and sitemap metadata routes**

Return explicit crawler rules and a canonical sitemap with sensible `changeFrequency` and `priority`. Do not use `noindex` on product, safety, privacy, pricing, open-source, or guide pages.

- [ ] **Step 4: Implement deterministic social images**

Use `ImageResponse` with a clean Liquid Aurora background, BranchSpace name, primary promise, and local-first trust line. Keep text within safe social crop margins.

- [ ] **Step 5: Implement a restrained llms.txt route**

Provide a concise product definition and links to the canonical product, safety, privacy, pricing, open-source, feature, and guide pages. Do not claim that llms.txt replaces ordinary crawlability or metadata.

- [ ] **Step 6: Verify static-export compatibility**

Run: `cd landing && npm test && npm run typecheck && npm run build`

Expected: PASS, or if a dynamic route conflicts with static export, replace it with a build-time public asset containing the same deterministic content.

- [ ] **Step 7: Commit discovery surfaces**

Run: `git add landing/src/app/robots.ts landing/src/app/sitemap.ts landing/src/app/opengraph-image.tsx landing/src/app/twitter-image.tsx landing/src/app/llms.txt landing/next.config.ts landing/tests/seo-geo.test.mjs && git commit -m "feat(landing): expose crawler discovery surfaces"`

## Task 4: Create focused product trust and conversion pages

**Files:**
- Create: `landing/src/app/components/content/ContentPage.tsx`
- Create: `landing/src/app/components/content/content-page.module.css`
- Create: `landing/src/app/features/worktree-hibernation/page.tsx`
- Create: `landing/src/app/features/developer-storage-analysis/page.tsx`
- Create: `landing/src/app/safety/page.tsx`
- Create: `landing/src/app/privacy/page.tsx`
- Create: `landing/src/app/open-source/page.tsx`
- Create: `landing/src/app/pricing/page.tsx`
- Modify: `landing/src/app/content/product.ts`
- Modify: `landing/tests/seo-geo.test.mjs`

- [ ] **Step 1: Add failing route-content tests**

Assert every route has a unique title, description, canonical URL, one clear H1, direct opening answer, relevant internal links, and no unsupported claims. Safety and privacy pages must explicitly define what never leaves the Mac and what BranchSpace never deletes.

- [ ] **Step 2: Run route tests**

Run: `cd landing && node --test tests/seo-geo.test.mjs`

Expected: FAIL because the focused routes do not exist.

- [ ] **Step 3: Build the reusable server content shell**

Include breadcrumb navigation, definition-led hero, compact table of contents when useful, related resources, and final product action. Use semantic article/main/section elements and descriptive link text.

- [ ] **Step 4: Write the two feature pages**

Explain worktree hibernation and developer storage analysis in plain language, including rebuildability, source protection, logical versus allocated size, hard-link uncertainty, Trash behavior, and restore workflow.

- [ ] **Step 5: Write safety, privacy, open-source, and pricing pages**

Use factual, direct answers. State that core scanning is local and offline, filenames are not uploaded, Basic is free forever/open source, and Pro is `$29` one time. Distinguish current behavior from future plans.

- [ ] **Step 6: Add metadata and breadcrumbs**

Use shared metadata helpers and `BreadcrumbList` JSON-LD for each route.

- [ ] **Step 7: Verify and commit trust pages**

Run: `cd landing && npm test && npm run typecheck && npm run build`

Expected: PASS and all six routes appear in static output.

Run: `git add landing/src/app/components/content landing/src/app/features landing/src/app/safety landing/src/app/privacy landing/src/app/open-source landing/src/app/pricing landing/src/app/content/product.ts landing/tests/seo-geo.test.mjs && git commit -m "feat(landing): publish product trust pages"`

## Task 5: Publish high-intent developer guides

**Files:**
- Create: `landing/src/app/content/guides.ts`
- Create: `landing/src/app/guides/[slug]/page.tsx`
- Create: `landing/src/app/guides/page.tsx`
- Create: `landing/src/app/components/content/GuideArticle.tsx`
- Modify: `landing/src/app/sitemap.ts`
- Modify: `landing/tests/seo-geo.test.mjs`

- [ ] **Step 1: Add failing guide-model tests**

Assert four exact slugs: `git-worktree-disk-space`, `clean-node-modules-safely`, `pnpm-hard-links-disk-usage`, and `hibernate-ai-agent-workspaces`. Require a direct answer, definitions, safe procedure, caveats, related links, author/publisher attribution, and updated date for every guide.

- [ ] **Step 2: Run the focused test**

Run: `cd landing && node --test tests/seo-geo.test.mjs`

Expected: FAIL because guide content and routes do not exist.

- [ ] **Step 3: Build the typed guide registry and static generation**

Use a closed typed registry, `generateStaticParams`, route-specific metadata, `BreadcrumbList`, and `TechArticle` schema. Return `notFound()` for unknown slugs.

- [ ] **Step 4: Write the four complete guides**

Answer the query in the opening paragraph, then explain the underlying storage behavior, risks, conservative safe steps, and where BranchSpace fits. Do not overstate APFS, pnpm hard-link, or immediately reclaimable storage behavior.

- [ ] **Step 5: Create the guides index and reciprocal links**

Link each guide from relevant feature/safety pages and link back to those pages from each guide. Add every guide URL to the sitemap.

- [ ] **Step 6: Verify guide output**

Run: `cd landing && npm test && npm run typecheck && npm run build`

Expected: PASS with all five guide routes statically exported.

- [ ] **Step 7: Commit the guide library**

Run: `git add landing/src/app/content/guides.ts landing/src/app/guides landing/src/app/components/content/GuideArticle.tsx landing/src/app/sitemap.ts landing/tests/seo-geo.test.mjs && git commit -m "feat(landing): publish developer storage guides"`

## Task 6: Strengthen internal linking, answer extraction, and structured relationships

**Files:**
- Create: `landing/src/app/components/seo/AnswerSummary.tsx`
- Create: `landing/src/app/components/seo/RelatedLinks.tsx`
- Modify: `landing/src/app/components/sections/FaqSection.tsx`
- Modify: `landing/src/app/page.tsx`
- Modify: `landing/src/app/features/worktree-hibernation/page.tsx`
- Modify: `landing/src/app/features/developer-storage-analysis/page.tsx`
- Modify: `landing/src/app/safety/page.tsx`
- Modify: `landing/src/app/privacy/page.tsx`
- Modify: `landing/src/app/open-source/page.tsx`
- Modify: `landing/src/app/pricing/page.tsx`
- Modify: `landing/src/app/guides/[slug]/page.tsx`
- Modify: `landing/tests/seo-geo.test.mjs`

- [ ] **Step 1: Add failing extraction and graph tests**

Assert concise answer summaries near route starts, descriptive internal anchor text, no orphan pages, valid FAQ content in visible HTML, and matching `FAQPage` schema only where the same questions and answers are shown to users.

- [ ] **Step 2: Run the focused test**

Run: `cd landing && node --test tests/seo-geo.test.mjs`

Expected: FAIL on answer summaries, route relationships, or FAQ schema.

- [ ] **Step 3: Add answer summaries and related links**

Use plain prose, short definition lists, and descriptive headings. Avoid keyword repetition and keep summaries independently understandable when extracted by a search or answer engine.

- [ ] **Step 4: Add visible FAQ schema parity**

Generate `FAQPage` JSON-LD directly from the same typed FAQ array rendered on the homepage. Remove the schema if questions are not visible.

- [ ] **Step 5: Verify the content graph**

Run: `cd landing && npm test && npm run typecheck && npm run build`

Expected: PASS with no orphan route in test output.

- [ ] **Step 6: Commit GEO content relationships**

Run: `git add landing/src/app/components/seo landing/src/app/components/sections/FaqSection.tsx landing/src/app/page.tsx landing/src/app/features landing/src/app/safety landing/src/app/privacy landing/src/app/open-source landing/src/app/pricing landing/src/app/guides landing/tests/seo-geo.test.mjs && git commit -m "feat(landing): strengthen answer-engine context"`

## Task 7: Verify search, crawl, structured data, and performance acceptance

**Files:**
- Create: `landing/tests/e2e/discoverability.spec.ts`
- Create: `landing/lighthouse.config.cjs`
- Modify: `landing/package.json`
- Modify: `landing/package-lock.json`
- Modify: `landing/README.md`

- [ ] **Step 1: Add discoverability browser tests**

Verify unique titles/descriptions/canonicals, one H1 per route, valid JSON-LD script parsing, robots and sitemap responses, guide routes, descriptive internal links, social metadata, no console errors, and meaningful HTML when JavaScript is disabled.

- [ ] **Step 2: Run the browser test and fix concrete failures**

Run: `cd landing && npm run test:e2e -- discoverability.spec.ts`

Expected: PASS after route-specific corrections.

- [ ] **Step 3: Validate generated output directly**

Run: `cd landing && npm run build`

Inspect `out/robots.txt`, `out/sitemap.xml`, `out/llms.txt`, the homepage HTML, one feature page, and one guide page. Confirm canonicals use the production origin and JSON-LD values match visible claims.

- [ ] **Step 4: Run Lighthouse acceptance**

Serve the static output locally and test homepage plus one guide page at a mobile profile.

Expected targets: Performance ≥95; Accessibility, Best Practices, and SEO =100; LCP <2.5s; INP <200ms where measurable; CLS <0.1.

- [ ] **Step 5: Correct performance and semantic issues**

Prioritize image sizing/compression, font loading, hydration scope, layout stability, semantic labels, and contrast. Do not remove meaningful content or reduced-motion support to improve a score.

- [ ] **Step 6: Run the complete landing acceptance suite**

Run: `cd landing && npm test && npm run typecheck && npm run build && npm run test:e2e`

Expected: All commands PASS.

- [ ] **Step 7: Document and commit discoverability acceptance**

Run: `git add landing/tests/e2e/discoverability.spec.ts landing/lighthouse.config.cjs landing/package.json landing/package-lock.json landing/README.md && git commit -m "test(landing): verify SEO and GEO readiness"`

