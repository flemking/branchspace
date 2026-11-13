---
name: BranchSpace for macOS
description: Hibernate inactive worktrees. Recover the space they actually occupy.
colors:
  accent: "#5B45D6"
  accent-dark: "#9C8CFF"
  active: "#0F7B6C"
  active-dark: "#3FD6C2"
  recent: "#2F6FD6"
  recent-dark: "#7FB2FF"
  warning: "#9A5B00"
  warning-dark: "#FFB84D"
  hibernated: "#007A99"
  hibernated-dark: "#5AD1F0"
  danger: "#C0362C"
  danger-dark: "#FF7A6E"
typography:
  hero-numeral:
    fontFamily: "SF Pro Rounded (system)"
    fontSize: "40pt, scaled with text size"
    fontWeight: 600
    letterSpacing: "-0.6pt"
  title:
    fontFamily: "SF Pro Rounded (system)"
    fontSize: "title2"
    fontWeight: 600
  body:
    fontFamily: "SF Pro (system)"
    fontSize: "body"
  meta:
    fontFamily: "SF Pro (system)"
    fontSize: "subheadline"
  path:
    fontFamily: "SF Mono (system monospaced)"
    fontSize: "callout"
rounded:
  badge: "5pt"
  control: "7pt"
  surface: "12pt"
  hero: "18pt"
spacing:
  xxs: "2pt"
  xs: "4pt"
  s: "8pt"
  m: "12pt"
  l: "16pt"
  xl: "24pt"
  xxl: "32pt"
  xxxl: "48pt"
components:
  status-badge:
    rounded: "capsule"
    padding: "3pt 8pt"
    typography: "{typography.meta}"
  quiet-surface:
    rounded: "{rounded.surface}"
---

# BranchSpace for macOS — design system

Tokens live in `BranchSpaceApp/Views/DesignSystem/BSTokens.swift`; components in `BSComponents.swift`.

## Overview

BranchSpace is a native macOS 26 app, and it should feel like one a fluent Mac user trusts on sight: the craft of
Tower and Linear (tight type, keyboard-first, restrained motion) with the storage moments of DaisyDisk and CleanMyMac
(a storage ring you understand in a glance, a reclaim you can feel). The product is about trust, so the interface is
calm: every destructive step says what changes, why it's safe, what stays untouched and how to restore it.

**Structure is native.** `NavigationSplitView` with a system sidebar, a unified toolbar, a native `Table`, `.inspector`
for detail, grouped `Form`s for settings-shaped content, system sheets. No custom window chrome.

**Liquid Glass is the control layer, plus the stats.** The sidebar and toolbar get it from the system. BranchSpace adds
glass to controls that float over content (the toolbar scan control, the cleanup toast) and to the stats surfaces: the
Overview hero and metric tiles sit on accent-tinted glass cards that tilt a few degrees toward the pointer with a gliding
highlight (`bsGlassPanel`, `bsTilt`; no tilt under Reduce Motion). Tables, the inspector, forms and sheets stay opaque.

## Redesign v2 (docs/redesign)

v2 supersedes the rules below where they disagree. Source: `docs/redesign/mockups/*V2.dc.html`, plan and decisions in
`docs/redesign/IMPLEMENTATION_PLAN.md`.

- **Type**: Lexend (bundled, `BSType` scale: hero 40, figure 34, stat 24, section 17, title 15, body 13, meta 12,
  caption 11). SF Mono stays for paths.
- **Canvas**: `bsPage()` — window background with a soft accent glow at the top (off under Reduce Transparency).
- **Cards**: `bsCard()` — quiet fill + hairline, radius 20 (24 for the hero, 14 for lists). One `accented` card per
  page leads to the primary action.
- **Category colors**: `BSKindColor` (system colors). Categories are the one place color stands for a kind.
- **Pieces**: `StatTile`, `BSChip`, `BSViewModePicker` (Map/List), `bsActionBar` (sticky "N selected · Clean X"),
  `StatusPill`, `BSTag`, `ExpandableRow`, `BSList`; charts `RingChart`, `ProportionBar`, `TrendChart`, `Sparkline`,
  `TreemapView`, `BubblePlot`.
- **Sidebar**: groups — (My Mac, Smart Care) · Clean up · History; badges; footer with free space and
  "Local only — nothing leaves this Mac".

## My Mac

My Mac is the first screen because the question people arrive with is "where did my disk go?", not "what can my
projects give back?". It answers in this order, top to bottom: how full the disk is (hero numeral, breakdown bar), how
what's ready to clean and how much will be free afterwards, then one primary action — Clean Up — then the rows in
three tiers ordered by risk (Safe to clean, Worth a look, Apps you may not need), then the folder map, collapsed.

- The hero is a storage ring with a legend, like macOS's own Storage settings, beside the volume name and one
  extra-large capsule button. Once it scrolls away, the same action pins to a bar at the bottom.
- Rows read like System Settings: a checkbox (only for what Clean Up can run), a white symbol on a colored rounded
  tile, a one-line title and detail, the size, and a chevron that opens the screen showing exactly what would change.
  Rows that can't run in Clean Up show their own small bordered button instead.
- Storage kinds use system colors (blue apps, purple developer data, orange documents…), as macOS does for storage.
  This is the one place colors stand for categories rather than state; the accent still marks what will be cleaned.
- Clean Up runs in the Free Space sheet, step by step, with receipts; project folders always open their review.

## Colors

- **One accent.** Brand purple, applied once with `.tint` at the window root. It marks primary actions, the
  reclaimable figure and donut slice, and the Dormant state. Never decoration, never page backgrounds.
- **State colors** each pair a distinct hue with a distinct SF Symbol, so state is never color alone:
  Active teal `bolt.fill`, Recent blue `clock`, Dormant accent `moon.zzz.fill`, Protected secondary label `lock.shield`,
  In use orange `lock.fill`, Hibernated cyan `moon.zzz`.
- Every color resolves for light, dark and both Increase Contrast appearances. Text uses system label colors.
- Backgrounds are the system window and content backgrounds. No tinted canvases, no radial glows.

## Typography

- SF Rounded for figures and titles (`bsRounded()`, `bsHeroNumeral()`, `Font.bsTitle`): the hero number, donut,
  metrics, headlines, section and inspector titles. SF Pro for body text, tables, forms and paths, so dense content
  stays crisp and native. Semantic text styles only, so text follows the user's size setting.
- Every size, count and percentage uses `.monospacedDigit()` and rolls with `.contentTransition(.numericText)`.
- Paths are SF Mono, truncated in the middle. Monospace is for data (paths, commands), never for flavor.
- Nothing essential is smaller than `.subheadline`. Titles live in the toolbar (`navigationTitle` +
  `navigationSubtitle`); content never repeats the window title.

## Layout

- Window minimum 920 × 600, default 1240 × 800. Sidebar 190–280, inspector 270–400.
- Overview content is centered with a 980pt maximum width and 24pt margins.
- The Worktrees table lays out from its visible width (the inspector floats over it on macOS 26): numeric columns are
  fixed, Branch and Repository share the rest. As it narrows, columns drop in priority order — the repository folds
  under the branch and Size goes, then Last Activity, then Status becomes its symbol. Flat and sortable by default;
  grouping by repository is opt-in. Branch names truncate in the middle; badges never stack.
- One spacing scale (`BSSpacing`); more space above a heading than below it.

## Elevation & Depth

- Depth comes from the system: sidebar and toolbar glass, sheet and inspector surfaces.
- Custom surfaces use `quietSurface()` — a quaternary fill, no border, no shadow. Never nest one in another.
- Floating glass controls (scan control, toast) get the system glass shadow and nothing more. Secondary controls on
  glass (cancel, dismiss) are neutral glass circles; only the primary action takes the accent.

## Shapes

- Radii: badge 5, control 7, surface 12, hero 18. A shape nested in another keeps corners concentric (inner radius = outer radius − padding).
- Capsules for badges and the floating scan control.

## Components

- **StatusBadge** — capsule (headers, inspector) or inline (table cells). Symbol + word, `.help` carries the detail.
- **SizeLabel** — byte count, tabular, rolling; reclaimable sizes are accent-colored, zero reads "—".
- **StorageDonut** — Swift Charts sectors: dormant reclaimable (accent), other reclaimable (accent 45%), kept
  (quaternary). Sweeping arc while discovering. Has an accessibility chart descriptor.
- **StorageBar** — segmented bar by state with a legend whose entries deep-link to the Worktrees filter.
- **ScanProgressRing** — 16pt ring in the toolbar scan control; indeterminate until the total is known.
- **MetricStrip / MetricTile** — each figure on its own tilting glass card, grouped in a `GlassEffectContainer`.
- **TrustSection** — a `Form` section headed by one of the four trust questions, always in order.
- **BSEmptyState** — `ContentUnavailableView`, one shape for every empty state.

## Motion

Each curve has one job (`BSMotion`): snappy for controls, smooth for settling, stream for rows arriving, a hero spring
for the donut and headline after a scan or cleanup, and one celebrate bounce for the reclaim. The authored moment is
the scan: the Scan button morphs into a progress capsule, rows stream in, the donut fills, and the capsule morphs back
with a checkmark. Under Reduce Motion everything becomes a 0.15s crossfade (`bsAnimation`, `withBSAnimation`).

## Do's and Don'ts

- **Do** use system controls: `Table`, `List(.sidebar)`, `Form(.grouped)`, `.inspector`, `.searchable`, menus,
  `.borderedProminent` for the one primary action in a sheet or inspector.
- **Do** put the progress of a scan in the toolbar scan control only; other surfaces show results, not spinners.
- **Do** keep the four trust questions in every cleanup review.
- **Don't** hand-roll glass cards (gradient fills, specular strokes) — use `.glassEffect`; the storage bar's sheen and
  the tilt highlight are the only drawn highlights. Keep glass off tables, forms and the inspector.
- **Don't** scale on hover, add colored halos, gradient text, or tracked uppercase eyebrows.
- **Don't** build tables out of stacks; don't nest cards; don't repeat the window title inside content.
- **Don't** read the raw scan state (`projects`, `scanProgress`) in views; read `model.presenter`.
