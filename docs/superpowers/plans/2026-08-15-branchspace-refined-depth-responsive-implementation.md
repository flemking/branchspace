# BranchSpace Refined Depth and Responsive App Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix Worktrees and Settings at every supported macOS window width and deepen the shared BranchSpace glass treatment across the native app and landing page.

**Architecture:** Add responsive presentation decisions at the native view boundary rather than changing project data or engine behavior. Centralize native glass rendering in the existing shared component file, make Project Detail adapt independently, and use shared CSS tokens/pseudo-elements for the matching web treatment.

**Tech Stack:** Swift 6, SwiftUI on macOS 14+, Swift Package Manager, Next.js, React, CSS, Node test runner, Browser/IAB.

---

## File map

- `apps/macos/BranchSpaceApp/Views/BranchSpaceComponents.swift`: shared refined-depth native glass surface and accessibility fallbacks.
- `apps/macos/BranchSpaceApp/Views/WorktreesView.swift`: width-aware list/detail presentation and compact navigation.
- `apps/macos/BranchSpaceApp/Views/ProjectDetailView.swift`: adaptive metrics, hero, and action layout.
- `apps/macos/BranchSpaceApp/Views/SettingsView.swift`: adaptive card grid and wrapping actions.
- `apps/macos/BranchSpaceApp/App/BranchSpaceApp.swift`: lower the window minimum so compact layouts can be exercised.
- `landing/src/app/globals.css`: shared refined-depth web glass tokens and surface treatments.
- `landing/tests/liquid-aurora.test.mjs`: static regression assertions for the new glass system.

### Task 1: Refined-depth native glass primitive

**Files:**
- Modify: `apps/macos/BranchSpaceApp/Views/BranchSpaceComponents.swift`

- [ ] **Step 1: Add platform accessibility inputs to the shared card**

Add these environment values to `BranchSpaceGlassCard`:

```swift
@Environment(\.accessibilityReduceTransparency) private var reduceTransparency
@Environment(\.colorSchemeContrast) private var contrast
```

- [ ] **Step 2: Replace the single material layer with a bounded layered surface**

Implement one material-bearing rounded rectangle, an iridescent tint wash, a top-left specular gradient, and two border strokes. Use an opaque pearl fallback when transparency is reduced:

```swift
private var surface: some ShapeStyle {
    reduceTransparency ? AnyShapeStyle(Color.white.opacity(0.96)) : AnyShapeStyle(.regularMaterial)
}

RoundedRectangle(cornerRadius: 22, style: .continuous)
    .fill(surface)
    .overlay { tintWash }
    .overlay { specularHighlight }
```

Keep hover scaling below `1.006`, disable it under Reduce Motion, and strengthen the border under Increase Contrast.

- [ ] **Step 3: Build the app target**

Run: `swift build --product BranchSpaceApp`

Expected: `Build complete!`

- [ ] **Step 4: Commit the focused change if the native app files are already tracked**

```bash
git add apps/macos/BranchSpaceApp/Views/BranchSpaceComponents.swift
git commit -m "style(macos): deepen native glass surfaces"
```

If the app foundation remains untracked, leave the verified file unstaged so the user's broader foundation remains intact.

### Task 2: Responsive Worktrees presentation

**Files:**
- Modify: `apps/macos/BranchSpaceApp/Views/WorktreesView.swift`
- Modify: `apps/macos/BranchSpaceApp/App/BranchSpaceApp.swift`

- [ ] **Step 1: Define presentation modes from available content width**

Add a private enum and deterministic selector:

```swift
private enum WorktreesPresentation {
    case compact
    case split
    case expanded

    static func resolve(width: CGFloat) -> Self {
        if width < 760 { return .compact }
        if width < 1040 { return .split }
        return .expanded
    }
}
```

- [ ] **Step 2: Make selection explicitly control compact navigation**

Add `@State private var compactShowsDetail = false`. Replace the inline selection binding with a binding whose setter stores `model.selectedProjectID` and sets `compactShowsDetail = true` when a project is selected in compact mode.

- [ ] **Step 3: Render width-appropriate content**

Wrap the main content region in `GeometryReader` and resolve its presentation from `proxy.size.width`:

```swift
GeometryReader { proxy in
    let presentation = WorktreesPresentation.resolve(width: proxy.size.width)
    Group {
        switch presentation {
        case .compact:
            compactContent
        case .split, .expanded:
            splitContent(presentation: presentation)
        }
    }
}
```

Expanded uses a 390–430 point list pane. Split uses a 300–350 point list pane. Compact shows either the full-width list or a detail surface with a visible Back button. Do not apply a minimum width to Project Detail.

- [ ] **Step 4: Make the header compact safely**

Use `ViewThatFits(in: .horizontal)` for the title/status row so “Grouped by repository” moves beneath the title instead of pushing outside the window.

- [ ] **Step 5: Permit compact window verification**

Change the main window minimum from `1180 × 760` to `860 × 640`. Keep the preferred light appearance.

- [ ] **Step 6: Build and manually exercise transitions**

Run: `swift build --product BranchSpaceApp`

Expected: `Build complete!`

Resize through 1400, 1050, and 860 points. Expected: no horizontal clipping; compact selection opens detail; Back returns to the same list and selection.

### Task 3: Adaptive Project Detail internals

**Files:**
- Modify: `apps/macos/BranchSpaceApp/Views/ProjectDetailView.swift`

- [ ] **Step 1: Replace the fixed two-column metric grid**

Use an adaptive column that becomes one column when the detail pane is narrow:

```swift
LazyVGrid(
    columns: [GridItem(.adaptive(minimum: 210, maximum: 360), spacing: 12)],
    spacing: 12
) { metricCards }
```

Keep cards full-width within their grid cells and preserve all four metrics.

- [ ] **Step 2: Make the project hero fit horizontally or stack**

Place the current horizontal hero and a compact vertical hero inside `ViewThatFits(in: .horizontal)`. The compact variant keeps repository, status, branch, path, worktree kind, and activity visible with wrapping or middle truncation.

- [ ] **Step 3: Make action controls wrap without clipping**

Use `ViewThatFits(in: .horizontal)` with the current horizontal button row first and a leading-aligned vertical layout second. Preserve all actions and labels.

- [ ] **Step 4: Build the native app**

Run: `swift build --product BranchSpaceApp`

Expected: `Build complete!`

### Task 4: Adaptive Settings grid

**Files:**
- Modify: `apps/macos/BranchSpaceApp/Views/SettingsView.swift`

- [ ] **Step 1: Replace the fixed Appearance/Edition HStack**

Wrap the settings content in `GeometryReader` and compute columns from available width:

```swift
let columns = proxy.size.width < 760
    ? [GridItem(.flexible(), spacing: 14)]
    : [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]
```

Keep Scan Location above the grid at full width. Put Privacy and Safety, Appearance, Edition, and Desktop Shortcuts in one `LazyVGrid` so cards pack naturally without a dead right half.

- [ ] **Step 2: Make Scan Location content responsive**

Use `ViewThatFits(in: .horizontal)` for folder metadata and status. Use a second `ViewThatFits` for action buttons, falling back to a leading-aligned vertical stack. Preserve Change Folder, Open in Finder, and Copy Path.

- [ ] **Step 3: Constrain content and preserve reachability**

Center settings content with `.frame(maxWidth: 1180)` and keep one vertical `ScrollView`. Remove fixed heights and ensure card text uses vertical fixed sizing where needed.

- [ ] **Step 4: Build and verify three widths**

Run: `swift build --product BranchSpaceApp`

Expected: `Build complete!`

Verify at 1400, 1050, and 860 points. Expected: two columns when useful, one column in compact mode, every card reachable, and no clipped buttons or paths.

### Task 5: Refined-depth landing-page glass

**Files:**
- Modify: `landing/src/app/globals.css`
- Modify: `landing/tests/liquid-aurora.test.mjs`

- [ ] **Step 1: Write regression assertions first**

Add assertions that the stylesheet defines the shared tokens and accessibility fallback:

```javascript
assert.match(css, /--glass-specular:/);
assert.match(css, /--glass-shadow:/);
assert.match(css, /@media\(prefers-reduced-transparency:reduce\)/);
assert.match(css, /\.glass-rim/);
```

- [ ] **Step 2: Run the landing test and observe failure**

Run: `npm test -- --test-name-pattern="Liquid Aurora"`

Expected: FAIL because the refined-depth tokens are not yet defined.

- [ ] **Step 3: Add glass tokens and reusable surface behavior**

Define:

```css
:root {
  --glass-fill: rgba(255,255,255,.62);
  --glass-fill-strong: rgba(255,255,255,.78);
  --glass-specular: rgba(255,255,255,.88);
  --glass-rim: rgba(95,92,154,.14);
  --glass-shadow: 0 22px 70px rgba(61,61,105,.10), 0 2px 8px rgba(61,61,105,.05);
}
```

Apply consistent top-edge highlights, inner shadows, backdrop saturation, and restrained hover lift to the navigation capsule, buttons, media frames, product demo, safety legend, pricing cards, FAQ rows, and final call to action. Do not change visible copy or add containers.

- [ ] **Step 4: Add accessibility fallbacks**

Under reduced transparency, use opaque pearl surfaces and remove backdrop filters. Preserve existing reduced-motion rules and strengthen outlines under increased contrast.

- [ ] **Step 5: Run landing verification**

Run:

```bash
npm run typecheck
npm test
npm run worker:test
npm run build
```

Expected: all commands pass and the production build generates all static routes.

### Task 6: Cross-surface visual and interaction verification

**Files:**
- Verify only; fix the owning file if a mismatch is found.

- [ ] **Step 1: Verify the website in Browser/IAB**

Check 1440 × 900, 1024 × 900, and 390 × 844. Confirm no horizontal overflow, asset loading, navigation, mobile menu, product tabs, FAQ expansion, hover/press states, and reduced-motion behavior.

- [ ] **Step 2: Compare accepted and current website renders**

Capture the latest browser screenshot and inspect it together with `/tmp/branchspace-liquid-aurora-final.png` using `view_image`. Record at least five comparison points: copy, first-viewport balance, typography, palette, media framing, spacing, and motion.

- [ ] **Step 3: Verify the native app**

Run BranchSpaceApp and inspect Worktrees and Settings at wide, medium, and compact window sizes. Confirm compact list/detail navigation, Back behavior, selection persistence, settings reachability, and no clipping.

- [ ] **Step 4: Run the complete Swift test suite**

Run: `swift test`

Expected: every package test passes.

- [ ] **Step 5: Run final repository checks**

Run: `git diff --check` and `git status --short`.

Expected: no whitespace errors; unrelated untracked files remain untouched.
