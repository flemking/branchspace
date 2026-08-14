# BranchSpace Liquid Aurora Landing and Discoverability Design

**Date:** 2026-08-15

**Status:** Ready for written-spec review

**Target:** `landing/` Next.js static site at `https://branchspace.webxify.com`

## Product outcome

BranchSpace should feel like the obvious premium macOS utility for developers with duplicated environments. The site must make the product understandable in one viewport, demonstrate its lifecycle model through precise interaction, and remain fully useful when JavaScript or motion is unavailable.

The redesign combines two coordinated workstreams:

1. A Liquid Aurora visual and motion system that communicates storage lifecycle rather than decorating a generic SaaS page.
2. A crawlable, source-backed SEO and generative-engine discovery surface that helps search systems understand, quote, and link to BranchSpace accurately.

## Goals

- Make the first viewport immediately communicate the problem, product, safety promise, and primary download action.
- Replace one-time fade-ins with purposeful, smooth, stateful interactions tied to BranchSpace concepts.
- Use a self-hosted contemporary SaaS typography system without runtime font requests.
- Keep all important copy, links, headings, and structured data server-rendered.
- Create a small set of useful, original pages that answer high-intent developer storage questions.
- Make the site discoverable by conventional search crawlers and ChatGPT Search while preserving a clear separation between search crawling and model-training crawling.
- Meet demanding performance, accessibility, and visual-fidelity acceptance criteria.

## Non-goals

- A blocking splash screen or animation that delays the headline or CTA.
- WebGL as a dependency for understanding the product.
- A generic blog, programmatic SEO pages, mass AI-generated content, or fabricated statistics, testimonials, ratings, downloads, or reviews.
- A subscription toggle, account flow, web dashboard, purchase backend, or cloud project upload.
- Replacing the native macOS app with a browser simulation.

## Design direction: Liquid Aurora

### Typography

- Self-host Geist Sans Variable for display, body, navigation, and controls.
- Self-host Geist Mono for paths, branches, package managers, storage measurements, commands, and technical annotations.
- Display headings use weights between 560 and 680, tight optical tracking, and fluid `clamp()` sizing.
- Body copy uses 16–20 px responsive sizing, generous line height, and a maximum readable line length of 66 characters.
- Buttons, tabs, metadata, FAQ summaries, and footer links receive explicit font sizes, weights, and line heights; no browser-default typography remains.

### Palette and material

- Page background: pearl white with a slight cool cast, not cream.
- Primary text: graphite-black with strong contrast.
- Accent spectrum: violet to sky blue to teal.
- Glass surfaces appear only for navigation, the hero product frame, and high-value lifecycle demonstrations.
- Open layouts, rails, layers, and full-width bands replace repetitive card grids.
- Shadows are broad and low-opacity. Borders use cool neutral alpha values. Inner highlights are reserved for glass edges.

### First viewport

The visible copy remains concise and stable:

- Brand: `BranchSpace`
- Navigation: `How it works`, `Safety`, `Pricing`, `Open source`
- Primary action: `Download for macOS`
- Secondary action: `View on GitHub`
- Product category: `The storage lifecycle manager for developers`
- H1: `Hibernate inactive worktrees. Recover the space they actually occupy.`
- Supporting promise: BranchSpace understands Git worktrees, branches, dependencies, and generated data without touching source code.
- Proof points: `Free open source edition`, `Pro lifetime edition`, `Local privacy`

The hero uses a 44/56 split on wide screens. Copy stays left; the interactive lifecycle preview occupies the right side without clipping. The next trust section remains partially visible at common laptop heights.

### Signature hero motion

The hero is server-rendered, then enhanced after first paint:

1. The BranchSpace mark resolves into a storage ring over approximately 650 ms.
2. Thin worktree paths branch behind the product frame.
3. Rebuildable dependency layers appear beside branches.
4. Layers converge into the reclaimable-space ring as the preview settles.
5. The app frame rises with a damped spring and responds to pointer position by at most 6 px.
6. The primary CTA gains a restrained magnetic response and moving edge highlight.
7. Scrolling transfers visual focus to the problem section without pinning or blocking the page.

The hero headline, description, CTA links, and preview fallback image are visible before hydration. Motion failure never hides content.

## Motion system

### Principles

- Motion explains duplication, understanding, protection, hibernation, and restoration.
- Idle state is calm. Continuous movement is limited to low-amplitude aurora lighting and a subtle local-status pulse.
- Default choreography uses transform and opacity. Layout animation is limited to the product preview and FAQ disclosures.
- No custom cursor, scroll hijacking, large continuously animated blur filters, or decorative text movement.
- Each animation has a reduced-motion equivalent that preserves the same information and final state.

### Section choreography

#### Problem

One dependency layer duplicates into three worktree environments as branches spread apart. Labels show `node_modules`, framework caches, and build outputs. The animation ends in a stable comparison, so the point remains readable without motion.

#### Why generic cleaners fail

A scanning line crosses a filesystem representation. Generic cleaners reveal file sizes; BranchSpace adds repository, worktree, lockfile, shared-store, and safety context. The comparison is semantic HTML with animated emphasis.

#### Lifecycle

A connected rail represents Scan → Understand → Review → Hibernate → Restore. Scroll progress moves one indicator along the rail and updates a compact explanatory panel. Every step remains clickable and keyboard operable.

#### Safety

Protected source, Git history, branches, lockfiles, environment files, and configuration form a stationary protected core. Generated layers peel away around it. The protected list remains visible text and is never represented only by animation.

#### Product preview

The preview contains real local UI state for Overview, Worktrees, Cleanup Review, and Restore Center. Switching views animates ring progress, row position, status badges, and explanatory copy. Arrow keys move between tabs; focus remains visible.

#### Pricing

Basic and Pro occupy one continuous comparison surface. Basic remains visibly useful. Pro uses a controlled iridescent edge and one-time purchase emphasis. There is no subscription switch.

#### Open source and FAQ

The open-source section visualizes local engines flowing into a protected safety boundary. FAQ disclosures animate height and opacity while retaining native details/summary semantics.

### Motion architecture

- Add `motion` as the only general animation dependency.
- Keep page sections as Server Components.
- Create focused Client Components for `MotionProvider`, `HeroLifecycleDemo`, `LifecycleRail`, `SafetyLayers`, `ProductDemo`, `MagneticLink`, and `SectionReveal`.
- Use Motion values for scroll progress and pointer transforms so React does not rerender on every frame.
- Lazy-mount below-fold motion islands with IntersectionObserver.
- Pause requestAnimationFrame work when the document is hidden.
- Use native scroll behavior. Do not add Lenis or an equivalent scroll controller.
- Treat any Canvas effect as decorative, dynamically imported, and disposable without affecting layout or copy.

### Responsive and reduced motion behavior

- Desktop receives the full hero composition and scroll-linked rail.
- Tablet reduces depth and removes pointer parallax.
- Mobile uses stacked composition, tap-driven preview states, and short spring transitions; it does not use pinned scenes.
- `prefers-reduced-motion: reduce` disables scroll-linked transforms, count-up animation, parallax, and ambient drift. Content appears immediately in its final state.
- Interactive targets remain at least 44 px, focus order follows DOM order, and no hover-only information exists.

## Information architecture for SEO and GEO

The site expands from one page into a small, intentional static information architecture:

- `/` — product promise, core workflow, safety, pricing, open source, and FAQ.
- `/features/worktree-hibernation/` — what hibernation removes, preserves, and records.
- `/features/developer-storage-analysis/` — logical size, allocated size, hard links, shared stores, and APFS uncertainty.
- `/safety/` — immutable protections, Trash behavior, stale-plan behavior, and restoration guarantees.
- `/privacy/` — offline operation, no account requirement, no project-data or filename uploads, and website measurement policy.
- `/open-source/` — Basic edition, shared engines, license, repository architecture, and contribution links.
- `/pricing/` — Basic versus Pro with the $29 one-time purchase stated consistently.
- `/guides/git-worktree-disk-space/` — why worktrees duplicate rebuildable environments and how to inspect them.
- `/guides/clean-node-modules-safely/` — safe manual concepts, package-manager differences, and BranchSpace behavior.
- `/guides/pnpm-hard-links-disk-usage/` — why logical size can overstate reclaimable space.
- `/guides/hibernate-ai-agent-workspaces/` — safe lifecycle guidance for Codex, Cursor, Claude, Aider, Windsurf, and Continue workspaces.

Guide pages are original technical references, not keyword variants. Each includes a direct answer, definitions, examples, caveats, last-reviewed date, author/maintainer identity, links to relevant source code or official documentation, and a concise BranchSpace workflow.

## Metadata and crawlability

- Set `metadataBase` to `https://branchspace.webxify.com`.
- Use a title template and unique title, description, canonical URL, Open Graph metadata, Twitter card metadata, and social image for every route.
- Add a static 1200×630 BranchSpace Open Graph image with accurate alt text.
- Add `robots.ts` and `sitemap.ts` using Next.js metadata file conventions.
- Allow standard search crawlers and `OAI-SearchBot`.
- Disallow `GPTBot` to separate ChatGPT Search discoverability from optional model-training crawling.
- Include all public routes and relevant images in the sitemap.
- Do not add `noindex`, JavaScript challenges, or authentication to public content.
- Add `public/llms.txt` only as a concise navigation aid for tools that choose to use the emerging convention. It is not treated as a ranking mechanism or a substitute for crawlable pages.

## Structured data

JSON-LD is emitted in server-rendered HTML and must match visible content exactly:

- `Organization` for Webxify/BranchSpace ownership and official links.
- `WebSite` for the canonical site identity.
- `SoftwareApplication` with `DeveloperApplication`, macOS 14+, Basic price `0 USD`, Pro price `29 USD`, download URL, and operating system.
- `BreadcrumbList` on feature, guide, safety, privacy, pricing, and open-source pages.
- `TechArticle` on guide pages with headline, description, author, date published, date modified, and canonical URL.
- `FAQPage` only on pages where the full questions and answers are visibly present.

No `AggregateRating`, review, download count, award, or unsupported product claim is emitted until the repository has real evidence for it.

## Content design for generative discovery

- Start each guide with a 40–70 word direct answer suitable for quotation.
- Define BranchSpace-specific terms consistently: hibernate, wake, generated data, immediately reclaimable space, Trash-dependent recovery, logical size, and allocated size.
- Use descriptive headings phrased around real developer questions.
- Put commands, paths, and package-manager differences in semantic code blocks and comparison tables.
- State uncertainty explicitly, especially for pnpm hard links, shared stores, and APFS sharing.
- Link claims to public source code, safety documentation, or official package-manager/Git documentation.
- Add `Last reviewed` dates and named maintainership without pretending that freshness guarantees ranking.
- Avoid keyword stuffing, hidden FAQ content, duplicated answer pages, and unsupported claims of guaranteed recovery.

## Performance contract

- Largest Contentful Paint: under 2.5 seconds at the 75th percentile.
- Interaction to Next Paint: under 200 ms at the 75th percentile.
- Cumulative Layout Shift: under 0.1 at the 75th percentile.
- Lighthouse mobile targets on the production export: Performance at least 95; Accessibility, Best Practices, and SEO at 100.
- Initial route JavaScript stays below 130 KB compressed, excluding framework code already required by Next.js.
- The hero screenshot is exported as AVIF and WebP with an explicit aspect ratio and PNG fallback.
- Fonts are subsetted, self-hosted, preloaded, and use `font-display: swap`.
- Below-fold animation modules and decorative assets are lazy-loaded.
- No animation changes document flow after initial layout.

## Privacy-preserving measurement

- Core product privacy claims remain limited to the macOS app and are not weakened by the website.
- Search Console and Bing Webmaster Tools provide indexing diagnostics.
- Cloudflare Web Analytics may provide aggregate, cookie-free page performance and referral measurement if enabled explicitly.
- ChatGPT referral traffic can be identified from normal referral/UTM data without adding invasive tracking.
- No session replay, fingerprinting, ad tracker, project identifier, or filename telemetry is introduced.

## Failure and fallback behavior

- With JavaScript disabled, users receive the full content, navigation, CTA links, pricing, FAQ answers, and static product imagery.
- If motion hydration fails, components remain in their final readable state.
- If the decorative Canvas module fails or is unsupported, the aurora CSS background remains.
- If the GitHub release URL is unavailable, the site keeps the GitHub repository and release-history links visible.
- Broken structured data fails tests and blocks release; it never replaces visible content.
- Missing guide metadata fails the static build rather than emitting incomplete pages.

## File and component boundaries

The implementation plan should split the current monolithic page and stylesheet into focused units:

- `landing/src/app/layout.tsx` — root metadata, fonts, and global providers.
- `landing/src/app/page.tsx` — server composition only.
- `landing/src/app/components/navigation/` — desktop/mobile navigation and section state.
- `landing/src/app/components/motion/` — motion provider, reveal primitive, magnetic link, and reduced-motion helpers.
- `landing/src/app/components/hero/` — hero copy, lifecycle demo, and fallback media.
- `landing/src/app/components/sections/` — problem, comparison, lifecycle, safety, product, pricing, open source, and FAQ sections.
- `landing/src/app/components/seo/JsonLd.tsx` — safe server-rendered JSON-LD serialization.
- `landing/src/app/content/` — canonical product facts, route metadata, guide records, FAQ, and pricing data.
- `landing/src/app/guides/[slug]/page.tsx` — statically generated guide pages.
- `landing/src/app/robots.ts` and `landing/src/app/sitemap.ts` — crawler surfaces.
- `landing/src/app/globals.css` plus focused CSS modules — tokens and component-specific presentation.
- `landing/tests/` — metadata, content, schema, reduced-motion, navigation, and static-export tests.

No client component owns canonical product copy, pricing, safety invariants, or structured data.

## Testing and acceptance

### Automated

- Unit tests validate canonical product facts, route metadata uniqueness, internal links, guide requirements, FAQ visibility, and JSON-LD values.
- Schema tests reject hidden or unsupported claims and confirm prices, operating system, canonical URLs, and breadcrumbs.
- Static export tests confirm every planned route emits HTML, canonical metadata, Open Graph tags, sitemap entries, and crawlable text.
- Browser tests cover navigation, all product-preview states, lifecycle selection, FAQ disclosure, keyboard operation, reduced motion, and mobile menu behavior.
- Visual snapshots cover 1440×1024, the current in-app browser viewport, 390×844, and reduced-motion mode.
- A production Lighthouse run enforces the stated budgets.

### Manual

- Compare the accepted design concept and implementation side by side for typography, first-viewport balance, color, asset framing, section rhythm, motion timing, responsive collapse, and visible copy.
- Verify no clipped content, accidental line breaks, hidden CTA, inert control, layout shift, or unprofessional mobile fallback remains.
- Validate JSON-LD with Schema.org tooling and Google Rich Results Test where eligible.
- Verify `robots.txt`, `sitemap.xml`, canonical URLs, Open Graph previews, and crawler access after deployment.
- Confirm `OAI-SearchBot` is allowed and `GPTBot` is disallowed by the published robots policy.

## Release sequence

1. Build tokens, fonts, layout shell, and non-blocking motion foundations.
2. Implement and visually approve the first viewport at desktop and mobile dimensions.
3. Implement each animated section as an isolated slice with immediate browser comparison.
4. Add metadata, structured data, robots, sitemap, and social assets.
5. Add the high-value feature, safety, privacy, pricing, open-source, and guide routes.
6. Run functional, accessibility, schema, performance, and visual-fidelity gates.
7. Deploy the static export to a preview URL and validate crawler-visible output before production release.

## Authoritative references

- [Google SEO Starter Guide](https://developers.google.com/search/docs/fundamentals/seo-starter-guide)
- [Google guidance for AI features](https://developers.google.com/search/docs/fundamentals/ai-optimization-guide)
- [Google SoftwareApplication structured data](https://developers.google.com/search/docs/appearance/structured-data/software-app)
- [Google Core Web Vitals](https://developers.google.com/search/docs/appearance/core-web-vitals)
- [OpenAI Publishers and Developers FAQ](https://help.openai.com/en/articles/12627856-publishers-and-developers-faq)
- [Next.js metadata and social-image conventions](https://nextjs.org/docs/app/getting-started/metadata-and-og-images)
