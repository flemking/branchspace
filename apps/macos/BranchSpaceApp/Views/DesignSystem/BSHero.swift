import SwiftUI

// The hero screens (Smart Scan, Space Lens): one big emblem, a few words, one big round button. They are the one
// place BranchSpace paints its canvas — a soft mesh of the accent behind everything — so the moment of scanning and
// cleaning feels like an event. Every other screen keeps the system's plain backgrounds.

/// The soft accent mesh behind a hero screen. Quieter in light mode; still under Reduce Transparency it's a flat tint.
struct HeroBackdrop: View {
    var tint: Color = BSColor.accent
    var secondary: Color = BSColor.hibernated
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            Rectangle().fill(.background)
            if reduceTransparency {
                Rectangle().fill(tint.opacity(colorScheme == .dark ? 0.14 : 0.07))
            } else {
                MeshGradient(
                    width: 3, height: 3,
                    points: [
                        [0, 0], [0.5, 0], [1, 0],
                        [0, 0.5], [0.55, 0.45], [1, 0.5],
                        [0, 1], [0.5, 1], [1, 1]
                    ],
                    colors: [
                        tint.opacity(0.55), secondary.opacity(0.35), tint.opacity(0.25),
                        secondary.opacity(0.25), tint.opacity(0.45), secondary.opacity(0.2),
                        tint.opacity(0.2), secondary.opacity(0.4), tint.opacity(0.5)
                    ]
                )
                .opacity(colorScheme == .dark ? 0.6 : 0.32)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// The big emblem in the middle of a hero screen: a glowing disc with a symbol, a ring that spins while busy and fills
/// with progress when it's known.
struct HeroEmblem: View {
    let symbol: String
    var tint: Color = BSColor.accent
    var isBusy = false
    /// 0...1 when known; draws a filling ring instead of the spinning arc.
    var progress: Double?
    /// Nil follows the hero screen's height (`heroEmblemSize`).
    var size: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.heroEmblemSize) private var environmentSize
    @State private var isBreathing = false

    var body: some View {
        let size = self.size ?? environmentSize
        ZStack {
            // Soft glow.
            Circle()
                .fill(RadialGradient(colors: [tint.opacity(0.45), tint.opacity(0)], center: .center, startRadius: 0, endRadius: size * 0.62))
                .frame(width: size * 1.25, height: size * 1.25)
                .scaleEffect(isBreathing ? 1.06 : 0.96)

            // Glass disc.
            Circle()
                .fill(.clear)
                .frame(width: size * 0.82, height: size * 0.82)
                .glassEffect(.regular.tint(tint.opacity(0.18)), in: .circle)

            // The colored core with its symbol.
            Circle()
                .fill(LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: size * 0.5, height: size * 0.5)
                .shadow(color: tint.opacity(0.45), radius: 18, y: 8)
                .overlay {
                    Image(systemName: symbol)
                        .font(.system(size: size * 0.22, weight: .semibold))
                        .foregroundStyle(.white)
                        .symbolEffect(.pulse, options: .repeating, isActive: isBusy && !reduceMotion)
                        .contentTransition(.symbolEffect(.replace))
                }

            if isBusy || progress != nil {
                Circle()
                    .stroke(.white.opacity(0.12), lineWidth: 6)
                    .frame(width: size * 0.98, height: size * 0.98)
            }
            if let progress {
                Circle()
                    .trim(from: 0, to: max(0.02, min(progress, 1)))
                    .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: size * 0.98, height: size * 0.98)
                    .bsAnimation(BSMotion.smooth, value: progress)
            } else if isBusy {
                SpinningArc(tint: tint)
                    .frame(width: size * 0.98, height: size * 0.98)
                    .transition(.opacity)
            }
        }
        .frame(width: size * 1.1, height: size * 1.1)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { isBreathing = true }
        }
        .accessibilityHidden(true)
    }
}

/// The arc that circles the emblem while something runs. Its own view, so it starts spinning whenever it appears.
private struct SpinningArc: View {
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSpinning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.26)
            .stroke(
                AngularGradient(colors: [tint.opacity(0), tint], center: .center, startAngle: .degrees(0), endAngle: .degrees(94)),
                style: StrokeStyle(lineWidth: 6, lineCap: .round)
            )
            .rotationEffect(.degrees(isSpinning ? 360 : 0))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { isSpinning = true }
            }
    }
}

/// The one big round action of a hero screen: Scan, Clean, Stop, Done.
struct BigRoundButton: View {
    let title: String
    var isProminent = true
    var isEnabled = true
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    var body: some View {
        ZStack {
            if isProminent && isEnabled {
                // A quiet ring that breathes out from the button, inviting the click.
                Circle()
                    .stroke(BSColor.accent.opacity(0.5), lineWidth: 2)
                    .frame(width: 104, height: 104)
                    .scaleEffect(isPulsing ? 1.3 : 1)
                    .opacity(isPulsing ? 0 : 0.8)
                    .allowsHitTesting(false)
            }
            button
        }
        .frame(width: 140, height: 140)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { isPulsing = true }
        }
    }

    @ViewBuilder
    private var button: some View {
        let label = Text(title)
            .font(.title2.weight(.semibold))
            .bsRounded()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: 92, height: 92)
        if isProminent {
            Button(action: action) { label }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .disabled(!isEnabled)
                .keyboardShortcut(.defaultAction)
        } else {
            Button(action: action) { label }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .disabled(!isEnabled)
                .keyboardShortcut(.cancelAction)
        }
    }
}

/// The big headline of a hero screen.
struct HeroTitle: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(spacing: BSSpacing.s) {
            Text(title)
                .font(.system(size: 38, weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
                .contentTransition(.numericText())
            if let subtitle {
                Text(subtitle)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}


extension EnvironmentValues {
    /// How big a hero screen's emblem is: smaller in a short window, so the big button always fits.
    @Entry var heroEmblemSize: CGFloat = 220
}

/// Lays out a hero screen: centered in the window when it fits, scrolling when the window is short, with the emblem
/// sized to the height so the big button stays in view.
struct HeroScreen<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content()
                    .padding(.horizontal, BSSpacing.xl)
                    .padding(.vertical, BSSpacing.l)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.never)
            .environment(\.heroEmblemSize, min(220, max(110, (proxy.size.height - 400) * 0.6)))
        }
    }
}

extension View {
    /// Wraps a hero screen's column in `HeroScreen`.
    func heroScreen() -> some View { HeroScreen { self } }
}
