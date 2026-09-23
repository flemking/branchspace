import AppKit
import SwiftUI

// BranchSpace design tokens. The durable rules behind them live in apps/macos/DESIGN.md.
//
// Structure is native macOS 26: Liquid Glass belongs to the navigation and control layer (sidebar, toolbar, the
// floating scan control and toast). Content — tables, the inspector, forms, sheets — stays opaque and calm, and
// never gets glass, shadows or hover scaling.

/// The spacing scale. Every padding and stack spacing in the app is one of these.
enum BSSpacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let xxxl: CGFloat = 48
}

/// Corner radii. A shape nested in another keeps its corners concentric (inner radius = outer radius − padding);
/// system surfaces (sheets, the inspector, the toolbar) keep their own shapes.
enum BSRadius {
    static let badge: CGFloat = 5
    static let control: CGFloat = 7
    static let surface: CGFloat = 12
    static let hero: CGFloat = 18
}

/// Semantic colors. One accent, applied once with `.tint` at the window root; state colors that are each distinct in
/// hue and symbol so no state is identified by color alone. Every color resolves against the current appearance,
/// including the Increase Contrast variants.
enum BSColor {
    /// The brand accent: primary actions, the reclaimable figure and slice, and the Dormant state.
    static let accent = dynamic(light: 0x5B45D6, dark: 0x9C8CFF, contrastLight: 0x3F2BB8, contrastDark: 0xB8ADFF)

    static let active = dynamic(light: 0x0F7B6C, dark: 0x3FD6C2, contrastLight: 0x075A4F, contrastDark: 0x6FE8D8)
    static let recent = dynamic(light: 0x2F6FD6, dark: 0x7FB2FF, contrastLight: 0x1F52A8, contrastDark: 0xA6CBFF)
    static let warning = dynamic(light: 0x9A5B00, dark: 0xFFB84D, contrastLight: 0x7A4700, contrastDark: 0xFFCB7A)
    static let hibernated = dynamic(light: 0x007A99, dark: 0x5AD1F0, contrastLight: 0x005C73, contrastDark: 0x8ADFF5)
    static let danger = dynamic(light: 0xC0362C, dark: 0xFF7A6E, contrastLight: 0x9A2A22, contrastDark: 0xFF9D94)
    static let protected = Color(nsColor: .secondaryLabelColor)

    /// Measured storage that isn't rebuildable, in the storage bar and donut.
    static let kept = Color(nsColor: .quaternaryLabelColor)

    private static func dynamic(light: UInt32, dark: UInt32, contrastLight: UInt32, contrastDark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
            case .darkAqua: return NSColor(hex: dark)
            case .accessibilityHighContrastAqua: return NSColor(hex: contrastLight)
            case .accessibilityHighContrastDarkAqua: return NSColor(hex: contrastDark)
            default: return NSColor(hex: light)
            }
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// Motion. Each curve has one job; `bsAnimation` swaps any of them for a short crossfade under Reduce Motion.
enum BSMotion {
    /// Controls changing state: the scan button morphing, toggles, selection.
    static let snappy = Animation.snappy(duration: 0.24)
    /// Content settling after a change: progress becoming determinate, panes resizing.
    static let smooth = Animation.smooth(duration: 0.4)
    /// Rows and slices arriving while a scan streams.
    static let stream = Animation.easeOut(duration: 0.3)
    /// The storage donut and hero number settling after a scan or a cleanup.
    static let hero = Animation.spring(duration: 0.9, bounce: 0.12)
    /// The reclaim moment.
    static let celebrate = Animation.bouncy(duration: 0.6, extraBounce: 0.08)
    /// What every animation becomes under Reduce Motion.
    static let reduced = Animation.easeInOut(duration: 0.15)

    /// `animation`, or its Reduce Motion stand-in.
    static func resolved(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? reduced : animation
    }
}

private struct BSAnimationModifier<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: Value

    func body(content: Content) -> some View {
        content.animation(BSMotion.resolved(animation, reduceMotion: reduceMotion), value: value)
    }
}

extension View {
    /// `.animation(_:value:)` that honors Reduce Motion.
    func bsAnimation<Value: Equatable>(_ animation: Animation, value: Value) -> some View {
        modifier(BSAnimationModifier(animation: animation, value: value))
    }
}

/// `withAnimation` that honors Reduce Motion.
@MainActor
func withBSAnimation<Result>(_ animation: Animation, reduceMotion: Bool, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(BSMotion.resolved(animation, reduceMotion: reduceMotion), body)
}

// MARK: - Typography

extension Font {
    /// Screen-level titles inside content (the inspector header, sheet headers).
    static let bsTitle = Font.system(.title2, design: .rounded, weight: .semibold)
    static let bsHeadline = Font.headline
    static let bsBody = Font.body
    static let bsSecondary = Font.callout
    static let bsMeta = Font.subheadline
}

extension View {
    /// SF Rounded, for figures and titles: the big numbers, headlines and section titles carry BranchSpace's voice,
    /// while body text, tables and forms stay in SF Pro.
    func bsRounded() -> some View { fontDesign(.rounded) }
}

/// The large figure in the Overview hero and the review sheet header: SF Rounded semibold with tabular digits, scaled
/// with the user's text size.
private struct HeroNumeralModifier: ViewModifier {
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 40

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .tracking(-0.6)
    }
}

extension View {
    func bsHeroNumeral() -> some View { modifier(HeroNumeralModifier()) }

    /// A file path: monospaced (it is data), truncated in the middle so both ends stay readable.
    func bsPath() -> some View {
        font(.callout.monospaced())
            .lineLimit(1)
            .truncationMode(.middle)
    }

    /// A bar pinned under scrolling content (sheet footers, the inspector's action, status bars), on the system bar
    /// material. A safe-area inset, not `safeAreaBar`: with a form underneath, `safeAreaBar` let the scroll view take the
    /// bar's clicks, so its buttons couldn't be pressed.
    func bsBottomBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            bar()
                .frame(maxWidth: .infinity)
                .background(.bar)
                .overlay(alignment: .top) { Divider() }
        }
    }

    /// The one content surface: a quiet fill with no border and no shadow. Never nest one inside another.
    func quietSurface(cornerRadius: CGFloat = BSRadius.surface) -> some View {
        background(.fill.quaternary, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
