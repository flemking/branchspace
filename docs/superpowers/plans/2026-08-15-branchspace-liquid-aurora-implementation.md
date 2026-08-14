# BranchSpace Liquid Aurora Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Transform the BranchSpace landing page into the approved Liquid Aurora experience with expressive, precise motion, premium typography, meaningful interactions, and excellent reduced-motion and responsive behavior.

**Architecture:** Keep the page primarily server-rendered and isolate animation in small client components. Centralize product copy and visual tokens, use Motion for scroll-linked and spring interactions, and preserve semantic HTML plus useful no-JavaScript fallbacks. Treat every animation as product communication: duplicated environments become storage pressure, reviewed generated data becomes reclaimable space, and hibernated projects remain restorable.

**Tech Stack:** Next.js 16 App Router, React 19, TypeScript, Motion 13.1.0, Geist Sans/Mono through `next/font`, CSS Modules and global design tokens, Node test runner, Playwright/browser QA.

---

## Task 1: Establish the premium typography and motion foundation

**Files:**
- Create: `landing/tests/liquid-aurora.test.mjs`
- Create: `landing/src/app/fonts.ts`
- Modify: `landing/package.json`
- Modify: `landing/package-lock.json`
- Modify: `landing/src/app/layout.tsx`
- Modify: `landing/src/app/globals.css`

- [ ] **Step 1: Write the failing foundation test**

Add source-level assertions that the landing package pins `motion` to `13.1.0`, the root layout applies Geist Sans and Geist Mono variables, and the global stylesheet exposes the `--font-sans`, `--font-mono`, `--aurora-violet`, `--aurora-blue`, and `--aurora-teal` tokens.

- [ ] **Step 2: Run the test and confirm the expected failure**

Run: `cd landing && node --test tests/liquid-aurora.test.mjs`

Expected: FAIL because Motion, font variables, and Aurora design tokens do not yet exist.

- [ ] **Step 3: Install Motion and add local font configuration**

Run: `cd landing && npm install motion@13.1.0`

Create `fonts.ts` using `Geist` and `Geist_Mono` from `next/font/google`, with CSS variables `--font-geist-sans` and `--font-geist-mono`. Apply both variables to `<body>` in `layout.tsx`.

- [ ] **Step 4: Add the Liquid Aurora token layer**

Define pearl, graphite, glass, violet, blue, teal, shadow, radius, easing, and typography aliases in `globals.css`. Use `--font-sans: var(--font-geist-sans)` and `--font-mono: var(--font-geist-mono)`.

- [ ] **Step 5: Verify the foundation**

Run: `cd landing && node --test tests/liquid-aurora.test.mjs && npm run typecheck`

Expected: PASS with no TypeScript errors.

- [ ] **Step 6: Commit the foundation**

Run: `git add landing/package.json landing/package-lock.json landing/src/app/fonts.ts landing/src/app/layout.tsx landing/src/app/globals.css landing/tests/liquid-aurora.test.mjs && git commit -m "feat(landing): establish Liquid Aurora foundation"`

## Task 2: Replace the monolithic page with semantic server sections

**Files:**
- Create: `landing/src/app/content/product.ts`
- Create: `landing/src/app/components/sections/TrustStrip.tsx`
- Create: `landing/src/app/components/sections/ProblemSection.tsx`
- Create: `landing/src/app/components/sections/CleanerComparison.tsx`
- Create: `landing/src/app/components/sections/LifecycleSection.tsx`
- Create: `landing/src/app/components/sections/SafetySection.tsx`
- Create: `landing/src/app/components/sections/PricingSection.tsx`
- Create: `landing/src/app/components/sections/OpenSourceSection.tsx`
- Create: `landing/src/app/components/sections/FaqSection.tsx`
- Modify: `landing/src/app/page.tsx`
- Modify: `landing/tests/content.test.mjs`

- [ ] **Step 1: Extend content tests around the approved story**

Assert that the rendered source includes the exact hero promise, local-first trust language, Scan → Understand → Review → Hibernate → Restore lifecycle, safe-data guarantees, Basic free-forever positioning, and Pro `$29` lifetime positioning.

- [ ] **Step 2: Run content tests and observe the structural failure**

Run: `cd landing && npm test`

Expected: FAIL on the new centralized content and section-module assertions.

- [ ] **Step 3: Create the typed product-content module**

Export immutable navigation, lifecycle, safety, comparison, pricing, and FAQ data from `content/product.ts`. Keep all product claims factual and avoid ratings, customer counts, download counts, or testimonials.

- [ ] **Step 4: Build semantic server sections**

Each section receives typed content, uses an accessible heading hierarchy, and works without client JavaScript. Keep `page.tsx` as a readable server composition rather than embedding section markup inline.

- [ ] **Step 5: Verify content and server boundaries**

Run: `cd landing && npm test && npm run typecheck`

Expected: PASS. No section other than explicit interactive islands begins with `"use client"`.

- [ ] **Step 6: Commit the semantic section architecture**

Run: `git add landing/src/app/page.tsx landing/src/app/content/product.ts landing/src/app/components/sections landing/tests/content.test.mjs && git commit -m "refactor(landing): compose semantic product story"`

## Task 3: Build reusable precision-motion primitives

**Files:**
- Create: `landing/src/app/components/motion/MotionProvider.tsx`
- Create: `landing/src/app/components/motion/SectionReveal.tsx`
- Create: `landing/src/app/components/motion/ParallaxGlow.tsx`
- Create: `landing/src/app/components/motion/MagneticLink.tsx`
- Create: `landing/src/app/components/motion/motion.css`
- Modify: `landing/src/app/layout.tsx`
- Modify: `landing/tests/liquid-aurora.test.mjs`

- [ ] **Step 1: Add failing tests for motion safety**

Assert that the provider uses `MotionConfig` with `reducedMotion="user"`, section reveals have a static initial fallback, pointer effects check fine-pointer capability, and magnetic links preserve native anchor semantics.

- [ ] **Step 2: Run the focused test**

Run: `cd landing && node --test tests/liquid-aurora.test.mjs`

Expected: FAIL because the motion primitives do not exist.

- [ ] **Step 3: Implement the provider and reveal primitive**

Use `LazyMotion` with `domAnimation`, `MotionConfig reducedMotion="user"`, spring-based reveals, and viewport `once: true`. Static content must be visible before hydration.

- [ ] **Step 4: Implement pointer parallax and magnetic links**

Map bounded pointer deltas to CSS transforms with gentle springs. Disable these effects for touch, coarse pointers, keyboard focus, and reduced-motion users. Reset transforms when the pointer leaves.

- [ ] **Step 5: Verify accessibility and typing**

Run: `cd landing && node --test tests/liquid-aurora.test.mjs && npm run typecheck`

Expected: PASS with semantic anchors and no animation-only content.

- [ ] **Step 6: Commit motion primitives**

Run: `git add landing/src/app/components/motion landing/src/app/layout.tsx landing/tests/liquid-aurora.test.mjs && git commit -m "feat(landing): add precision motion primitives"`

## Task 4: Create the animated lifecycle hero

**Files:**
- Create: `landing/src/app/components/hero/HeroSection.tsx`
- Create: `landing/src/app/components/hero/HeroLifecycleDemo.tsx`
- Create: `landing/src/app/components/hero/hero.module.css`
- Modify: `landing/src/app/page.tsx`
- Modify: `landing/tests/liquid-aurora.test.mjs`

- [ ] **Step 1: Specify hero behavior in a failing test**

Assert that the hero includes an accessible lifecycle illustration label, SVG worktree paths, dependency layers for npm/pnpm/Yarn/Bun, the real dashboard preview, primary Download and secondary GitHub actions, and a reduced-motion-safe implementation.

- [ ] **Step 2: Run the focused test**

Run: `cd landing && node --test tests/liquid-aurora.test.mjs`

Expected: FAIL because the hero lifecycle components do not exist.

- [ ] **Step 3: Implement the server hero shell**

Render the concise promise, factual subcopy, trust chips, and semantic actions on the server. Use `MagneticLink` only as progressive enhancement for pointer-capable devices.

- [ ] **Step 4: Implement the lifecycle animation island**

Animate a restrained sequence: BranchSpace mark resolves into storage orbit; branch paths draw; package-manager dependency layers accumulate; generated layers separate from a protected source core; the app window settles with a spring; reclaimable storage count resolves. Keep cycle duration calm, pause while offscreen, and never autoplay rapidly.

- [ ] **Step 5: Add static and reduced-motion fallbacks**

The illustration must remain understandable as a still composition. Under `prefers-reduced-motion`, show the final state without path drawing, parallax, or repeating transforms.

- [ ] **Step 6: Verify the hero**

Run: `cd landing && npm test && npm run typecheck && npm run build`

Expected: PASS and the route statically exports.

- [ ] **Step 7: Commit the hero**

Run: `git add landing/src/app/components/hero landing/src/app/page.tsx landing/tests/liquid-aurora.test.mjs && git commit -m "feat(landing): animate the BranchSpace lifecycle hero"`

## Task 5: Turn the story sections into scroll-linked product explanations

**Files:**
- Create: `landing/src/app/components/interactive/DuplicationDemo.tsx`
- Create: `landing/src/app/components/interactive/LifecycleRail.tsx`
- Create: `landing/src/app/components/interactive/SafetyLayers.tsx`
- Create: `landing/src/app/components/interactive/section-motion.module.css`
- Modify: `landing/src/app/components/sections/ProblemSection.tsx`
- Modify: `landing/src/app/components/sections/CleanerComparison.tsx`
- Modify: `landing/src/app/components/sections/LifecycleSection.tsx`
- Modify: `landing/src/app/components/sections/SafetySection.tsx`
- Modify: `landing/tests/liquid-aurora.test.mjs`

- [ ] **Step 1: Add failing narrative-interaction tests**

Assert that the problem demo visualizes one protected source core and duplicated rebuildable layers, the lifecycle rail exposes all five steps as text, and the safety demo lists both removable and protected categories.

- [ ] **Step 2: Run the focused test**

Run: `cd landing && node --test tests/liquid-aurora.test.mjs`

Expected: FAIL because the interactive narrative components do not exist.

- [ ] **Step 3: Build the duplication demo**

Use scroll progress to move duplicated dependency stacks apart while the shared repository core remains fixed. Ensure the visual labels communicate the same meaning without animation.

- [ ] **Step 4: Build the lifecycle rail**

Drive a single progress indicator through Scan, Understand, Review, Hibernate, and Restore. Use `useScroll`, `useSpring`, and `useTransform` without storing per-frame values in React state.

- [ ] **Step 5: Build the safety layers interaction**

Keep source, `.git`, branches, lockfiles, environment files, and configuration visually anchored. Let only generated data peel away on hover/focus/scroll, with an explicit “BranchSpace never touches” label.

- [ ] **Step 6: Verify narrative behavior**

Run: `cd landing && npm test && npm run typecheck && npm run build`

Expected: PASS; static export includes all explanatory text.

- [ ] **Step 7: Commit the narrative motion**

Run: `git add landing/src/app/components/interactive landing/src/app/components/sections landing/tests/liquid-aurora.test.mjs && git commit -m "feat(landing): add scroll-linked product storytelling"`

## Task 6: Upgrade the product demo, navigation, pricing, and FAQ interactions

**Files:**
- Rename: `landing/src/app/components/InteractiveProductPreview.tsx` to `landing/src/app/components/product/ProductDemo.tsx`
- Create: `landing/src/app/components/product/product-demo.module.css`
- Create: `landing/src/app/components/navigation/SiteHeader.tsx`
- Create: `landing/src/app/components/navigation/ActiveSectionNav.tsx`
- Modify: `landing/src/app/components/MobileMenu.tsx`
- Modify: `landing/src/app/components/sections/PricingSection.tsx`
- Modify: `landing/src/app/components/sections/FaqSection.tsx`
- Modify: `landing/src/app/page.tsx`
- Modify: `landing/tests/liquid-aurora.test.mjs`

- [ ] **Step 1: Add failing interaction-coverage tests**

Assert four product-demo tabs—Overview, Worktrees, Review, Restore—ARIA tab semantics, active-section navigation, native `<details>` FAQ controls, a visible lifetime-license statement, and keyboard-safe mobile navigation.

- [ ] **Step 2: Run the focused test**

Run: `cd landing && node --test tests/liquid-aurora.test.mjs`

Expected: FAIL on missing Review tab, active navigation, or upgraded semantics.

- [ ] **Step 3: Implement the product demo**

Animate tab-panel changes with shared layout transitions and modest crossfades. Keep all sample UI explicitly illustrative and consistent with the real app; do not present sample values as customer data.

- [ ] **Step 4: Implement precise navigation feedback**

Use IntersectionObserver for section highlighting and an animated underline. Preserve standard anchor links and browser history. Keep the mobile sheet focusable, Escape-closeable, and outside-click-closeable.

- [ ] **Step 5: Polish pricing and FAQ interactions**

Give Basic and Pro clear hierarchy without coercive motion. Animate FAQ disclosure through CSS grid rows while preserving native `<details>` behavior and reduced-motion preferences.

- [ ] **Step 6: Verify keyboard and build behavior**

Run: `cd landing && npm test && npm run typecheck && npm run build`

Expected: PASS with no hydration warnings in browser verification.

- [ ] **Step 7: Commit the interaction upgrade**

Run: `git add landing/src/app/components landing/src/app/page.tsx landing/tests/liquid-aurora.test.mjs && git commit -m "feat(landing): polish product interactions"`

## Task 7: Complete responsive, reduced-motion, and visual fidelity polish

**Files:**
- Modify: `landing/src/app/globals.css`
- Modify: `landing/src/app/components/hero/hero.module.css`
- Modify: `landing/src/app/components/motion/motion.css`
- Modify: `landing/src/app/components/interactive/section-motion.module.css`
- Modify: `landing/src/app/components/product/product-demo.module.css`
- Modify: `landing/public/assets/branchspace-dashboard.png`
- Create: `landing/public/assets/branchspace-dashboard.webp`
- Create: `landing/tests/responsive-motion.test.mjs`

- [ ] **Step 1: Add failing responsive and motion-policy tests**

Assert breakpoints for compact navigation and single-column layouts, `prefers-reduced-motion` overrides, `prefers-contrast` support, focus-visible styles, no horizontal overflow, and a modern image alternative.

- [ ] **Step 2: Run the focused test**

Run: `cd landing && node --test tests/responsive-motion.test.mjs`

Expected: FAIL because the complete responsive and accessibility policy is missing.

- [ ] **Step 3: Finish responsive composition**

Tune layouts at 1200px, 900px, 720px, and 480px. Simplify decorative layers on mobile while retaining the product story. Use `clamp()` for type and spacing and cap line lengths for comfortable reading.

- [ ] **Step 4: Finish interaction-state polish**

Add coherent hover, active, focus, loading, and pressed states. Keep all motion transform/opacity based, avoid layout animation for scroll-critical elements, and use a single family of spring/easing values.

- [ ] **Step 5: Create and wire the optimized dashboard image**

Generate a visually equivalent WebP at the display size with high quality and retain the PNG as fallback/source. Confirm there is no visible text degradation.

- [ ] **Step 6: Verify policy and build**

Run: `cd landing && npm test && npm run typecheck && npm run build`

Expected: PASS with no overflow or static-export failures.

- [ ] **Step 7: Commit fidelity polish**

Run: `git add landing/src/app landing/public/assets/branchspace-dashboard.png landing/public/assets/branchspace-dashboard.webp landing/tests/responsive-motion.test.mjs && git commit -m "style(landing): complete responsive Liquid Aurora polish"`

## Task 8: Perform browser, motion, and performance acceptance

**Files:**
- Create: `landing/tests/e2e/landing.spec.ts`
- Create: `landing/playwright.config.ts`
- Modify: `landing/package.json`
- Modify: `landing/package-lock.json`
- Modify: `landing/README.md`

- [ ] **Step 1: Add browser acceptance coverage**

Cover hero rendering, all section anchors, product-demo tabs, mobile menu, keyboard traversal, FAQ disclosure, reduced motion, no-JavaScript content, console errors, and horizontal overflow at desktop and mobile sizes.

- [ ] **Step 2: Run the browser suite and record failures**

Run: `cd landing && npm run test:e2e`

Expected: Initial failures expose any selector, motion, or responsive issues.

- [ ] **Step 3: Correct observed issues without weakening assertions**

Fix the smallest responsible component or style. Do not increase arbitrary timeouts to hide animation instability; wait on stable UI state or disable motion in tests.

- [ ] **Step 4: Inspect the result in a real browser**

Check 1440×1000, 1024×768, 390×844, and reduced-motion mode. Confirm animation pacing feels deliberate, scroll remains smooth, the CTA magnetic effect is subtle, and the page remains understandable as a static composition.

- [ ] **Step 5: Run final visual-track verification**

Run: `cd landing && npm test && npm run typecheck && npm run build && npm run test:e2e`

Expected: All commands PASS.

- [ ] **Step 6: Document and commit acceptance tooling**

Run: `git add landing/tests/e2e/landing.spec.ts landing/playwright.config.ts landing/package.json landing/package-lock.json landing/README.md && git commit -m "test(landing): verify Liquid Aurora experience"`

