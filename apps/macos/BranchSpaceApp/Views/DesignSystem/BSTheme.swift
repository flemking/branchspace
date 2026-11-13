import AppKit
import CoreText
import SwiftUI
import DeveloperData

// Redesign v2 tokens: Lexend, the category palette and the page background. Source of truth for the values is
// docs/redesign/mockups (v2 boards); the rules are in apps/macos/DESIGN.md.

// MARK: - Lexend

enum BSFont {
    static let family = "Lexend"

    /// Registers the bundled Lexend for this process. Without the bundle (tests, `swift run`) `Font.custom` falls back
    /// to the system font, so nothing breaks.
    static func register(bundle: Bundle = .main) {
        guard let fonts = bundle.resourceURL?.appendingPathComponent("Fonts"),
              let urls = try? FileManager.default.contentsOfDirectory(at: fonts, includingPropertiesForKeys: nil) else { return }
        for url in urls where url.pathExtension == "ttf" {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

/// The v2 type scale. Sizes follow the mockups and scale with the text style they're relative to.
enum BSType {
    /// The ring centre and the Done headline.
    static let hero = lexend(40, .bold, relativeTo: .largeTitle)
    /// Card figures ("70.7 GB").
    static let figure = lexend(34, .bold, relativeTo: .largeTitle)
    /// Stat tiles.
    static let stat = lexend(24, .bold, relativeTo: .title)
    /// Card and panel titles.
    static let section = lexend(17, .semibold, relativeTo: .title3)
    static let title = lexend(15, .semibold, relativeTo: .headline)
    static let body = lexend(13, .regular, relativeTo: .body)
    static let bodyMedium = lexend(13, .medium, relativeTo: .body)
    static let meta = lexend(12, .regular, relativeTo: .subheadline)
    static let caption = lexend(11, .regular, relativeTo: .caption)
    static let captionBold = lexend(11, .semibold, relativeTo: .caption)

    static func lexend(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        Font.custom(BSFont.family, size: size, relativeTo: style).weight(weight)
    }
}

// MARK: - Category palette

/// Colors that stand for a kind of storage. Apple's system colors, so they resolve for light, dark and Increase
/// Contrast; the mockups use their dark values.
enum BSKindColor {
    static let builds = BSColor.accent
    static let devTools = Color(nsColor: .systemPurple)
    static let apps = Color(nsColor: .systemBlue)
    static let appData = Color(nsColor: .systemCyan)
    static let documents = Color(nsColor: .systemOrange)
    static let media = Color(nsColor: .systemPink)
    static let homebrew = Color(nsColor: .systemBrown)
    static let system = Color(nsColor: .systemGray)
    static let free = Color(nsColor: .systemGreen)
    static let docker = Color(nsColor: .systemIndigo)
    static let ai = Color(nsColor: .systemTeal)
    static let browsers = Color(nsColor: .systemOrange)
    static let toolchains = Color(nsColor: .systemGray)
    static let warning = Color(nsColor: .systemOrange)
    static let danger = Color(nsColor: .systemRed)

    static func color(for kind: DiskBreakdown.Kind) -> Color {
        switch kind {
        case .rebuildable: builds
        case .developer: devTools
        case .apps: apps
        case .appData: appData
        case .documents: documents
        case .media: media
        case .trash: Color(nsColor: .systemGray)
        case .systemTools: homebrew
        case .other: system
        }
    }

    static func color(for category: DevDataCategory) -> Color {
        switch category {
        case .xcode: apps
        case .agentData, .mlModels: ai
        case .containers: docker
        case .packageCaches: homebrew
        case .testBrowsers, .appCaches: browsers
        case .toolchains, .editors: toolchains
        }
    }
}

// MARK: - Page background

/// The v2 canvas: the window background with a soft accent glow at the top in dark mode. Content sits on cards.
struct BSPageBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            if !reduceTransparency {
                RadialGradient(
                    colors: [BSColor.accent.opacity(scheme == .dark ? 0.16 : 0.07), .clear],
                    center: UnitPoint(x: 0.7, y: 0), startRadius: 0, endRadius: 700)
            }
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// A v2 page: Lexend body text on the page background.
    func bsPage() -> some View {
        font(BSType.body).background(BSPageBackground())
    }
}
