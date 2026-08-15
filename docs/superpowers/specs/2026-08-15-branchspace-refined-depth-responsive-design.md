# BranchSpace Refined Depth and Responsive App Design

## Objective

Strengthen BranchSpace's Liquid Glass identity without reducing readability, while fixing the Worktrees and Settings layouts so they remain usable across supported macOS window sizes.

The selected visual intensity is **Refined depth**: clearly layered and tactile, but calmer than a highly refractive or futuristic treatment.

## Visual System

Use one shared glass language across the landing page and native app:

- Pearl-white translucent surfaces with context-dependent opacity.
- Thin dual-tone borders: a white specular edge and a low-contrast violet, blue, or teal perimeter.
- Layered shadows consisting of a close soft shadow and a wider low-opacity ambient shadow.
- Subtle backdrop blur and saturation where the platform supports them.
- Restrained iridescent light that remains behind content and never reduces text contrast.
- Small hover or selection lifts, soft highlight travel, and spring-based transitions.
- Static, fully readable surfaces when Reduce Motion or Increase Contrast is enabled.

Glass is reserved for navigation, controls, media frames, key cards, inspectors, and calls to action. Plain page regions remain open so the interface does not become a wall of nested glass cards.

## Landing Page Refinement

The existing content, generated imagery, navigation, calls to action, typography, and section order remain unchanged.

Enhance:

- The sticky header and navigation capsule with clearer depth separation and a subtle top-edge highlight.
- Primary and secondary buttons with layered inner highlights and tactile hover/press states.
- Generated-image frames with translucent rims and restrained reflected color from their artwork.
- Product preview, safety legend, pricing cards, FAQ rows, and final call to action with a consistent glass surface primitive.
- Section transitions with sparse blurred light fields rather than adding new cards or visible copy.

The landing page must retain its current first-viewport balance, avoid horizontal overflow, and preserve the existing reduced-motion behavior.

## Worktrees Responsive Layout

### Expanded width

When enough content width is available, show:

1. Application sidebar.
2. Repository-grouped worktree list.
3. Selected project detail.

The list and detail panes divide only the space remaining after the sidebar. Each pane has a bounded minimum width, and neither may force content beyond the window. The detail area owns its vertical scrolling.

### Medium width

Collapse or hide the application sidebar using the existing macOS sidebar control. Keep a two-pane worktree list and detail layout with flexible proportions. Compact the header, search field, metric cards, and detail padding before removing information.

### Compact width

Show the worktree list as the primary surface. Selecting a worktree navigates to a full-width detail surface with an explicit Back action. Search and filters wrap or collapse into compact controls. The project-detail metric grid becomes one column when two columns would truncate labels or values.

### Interaction and state

- Preserve repository grouping, filtering, search, selection, and real project data.
- Keep the selected worktree stable while resizing unless it is no longer present.
- Avoid nested horizontal scrolling.
- Use smooth layout transitions when motion is enabled; use immediate transitions under Reduce Motion.
- Never hide safety state, cleanup eligibility, project path access, or the route back to the list.

## Settings Responsive Layout

Settings uses one adaptive content grid instead of independent fixed-width columns.

- Expanded: two balanced columns, with Scan Location spanning both columns and subsequent cards packed without large empty regions.
- Medium: two flexible columns where cards may span based on content needs.
- Compact: one column, full-width cards, vertically stacked actions, and wrapping path/status content.
- Every card sizes to its content; no fixed height is used to align unrelated cards.
- The settings content scrolls vertically as one surface, and the bottom-most card remains fully reachable.

Buttons use minimum intrinsic sizes and wrap into additional rows rather than clipping. Long paths truncate in the middle or wrap where appropriate, with the full value available through accessibility text and Copy Path.

## Component Boundaries

- A shared native glass container modifier owns material, border, highlight, shadow, contrast, and accessibility behavior.
- Worktrees owns its responsive pane-state decision and delegates list and detail content to focused subviews.
- Project Detail owns adaptive metric and action layouts without knowing the outer navigation mode.
- Settings owns one adaptive grid and reusable card/action-row components.
- Landing-page CSS variables and surface utility classes define the matching web glass treatment.

No scanner, storage, Git, cleanup, entitlement, or persistence behavior changes in this refinement.

## Accessibility and Performance

- Maintain readable contrast over every translucent surface.
- Preserve keyboard navigation, focus visibility, VoiceOver labels, and minimum control targets.
- Honor Reduce Motion, Increase Contrast, and Reduce Transparency on macOS.
- Avoid stacking multiple expensive blur layers over large scrolling regions.
- Prefer a single material-bearing container with lightweight inner highlights.

## Verification

### Native app

- Build and run the macOS app.
- Verify Worktrees and Settings at the minimum supported window, a medium window, and a wide desktop window.
- Confirm sidebar collapse, list-to-detail navigation, Back behavior, search, filters, selection persistence, vertical reachability, and no horizontal clipping.
- Verify Reduce Motion, Reduce Transparency, Increase Contrast, keyboard focus, and VoiceOver labels.

### Landing page

- Run type checking, tests, and a production build.
- Verify desktop, tablet, and mobile widths in the in-app browser.
- Confirm navigation, product tabs, FAQ, responsive overflow, asset loading, and reduced-motion behavior.
- Compare the final render with the approved Liquid Aurora visual direction and confirm the refinement changes depth without changing copy or information architecture.

## Acceptance Criteria

- Worktrees has no clipped list or detail content at supported window sizes.
- Compact Worktrees navigation always provides a clear path between list and detail.
- Settings has no dead half-page caused by fixed columns and every control remains reachable.
- Glass surfaces are visibly richer but remain calm, readable, and consistent.
- The website and app feel like one BranchSpace product family.
- No product behavior, safety guarantees, or visible marketing claims regress.
