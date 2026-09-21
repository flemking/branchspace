import AppKit
import SwiftUI

/// Brand and semantic color tokens for BranchSpace.
///
/// Every token below (other than `purpleGradient`'s fixed brand stops) resolves
/// dynamically against the active `NSAppearance`, so the app follows Light and
/// Dark mode instead of forcing a single fixed palette.
enum BranchSpacePalette {
    static let purple = dynamic(light: 0x5B45D6, dark: 0x9C8CFF)
    static let blue = dynamic(light: 0x2F6FD6, dark: 0x7FB2FF)
    static let teal = dynamic(light: 0x0F7B6C, dark: 0x3FD6C2)
    static let warning = dynamic(light: 0x9A5B00, dark: 0xFFB84D)
    static let ink = dynamic(light: 0x1F2130, dark: 0xECEDF3)
    static let muted = dynamic(light: 0x5B5E6E, dark: 0xA3A6B8)
    static let canvas = dynamic(light: 0xF6F7FB, dark: 0x0E0F14)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x17181F)

    /// Replaces the old translucent-white fills (roughly 28-60% white) on rows and icon tiles.
    static let surfaceSubtle = dynamic(
        light: .white.withAlphaComponent(0.55),
        dark: .white.withAlphaComponent(0.06)
    )

    /// Replaces the old translucent-white highlight strokes (roughly 78-94% white).
    static let specular = dynamic(
        light: .white.withAlphaComponent(0.70),
        dark: .white.withAlphaComponent(0.08)
    )

    /// Replaces the old faint white/black hairline strokes (roughly 7-10% opacity).
    static let hairline = dynamic(
        light: NSColor(hex: 0x0B0C1A).withAlphaComponent(0.08),
        dark: .white.withAlphaComponent(0.10)
    )

    /// Replaces the old translucent-black ring tracks and skeleton fills (roughly 6-7% black).
    static let track = dynamic(
        light: .black.withAlphaComponent(0.06),
        dark: .white.withAlphaComponent(0.10)
    )

    /// Brand gradient — kept as-is with fixed literal stops (not a per-appearance token).
    static let purpleGradient = LinearGradient(
        colors: [Color(red: 0.28, green: 0.10, blue: 0.58), purple, Color(red: 0.64, green: 0.48, blue: 0.98)],
        startPoint: .leading,
        endPoint: .trailing
    )

    private static func dynamic(light: Int, dark: Int) -> Color {
        dynamic(light: NSColor(hex: light), dark: NSColor(hex: dark))
    }

    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil, dynamicProvider: { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        }))
    }
}

private extension NSColor {
    convenience init(hex: Int) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
