import SwiftUI

enum BranchSpaceMotion {
    static let reveal = Animation.spring(response: 0.62, dampingFraction: 0.86)
    static let hover = Animation.easeOut(duration: 0.18)
    static let number = Animation.easeOut(duration: 0.55)
}

struct BranchSpaceReveal<Content: View>: View {
    let delay: Double
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    init(delay: Double = 0, @ViewBuilder content: @escaping () -> Content) {
        self.delay = delay
        self.content = content
    }

    var body: some View {
        content()
            .opacity(isVisible ? 1 : 0)
            .offset(y: isVisible ? 0 : 14)
            .onAppear {
                if reduceMotion {
                    isVisible = true
                } else {
                    withAnimation(BranchSpaceMotion.reveal.delay(delay)) {
                        isVisible = true
                    }
                }
            }
    }
}

struct BranchSpaceGlassCard<Content: View>: View {
    let tint: Color
    let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var isHovering = false

    init(tint: Color = BranchSpacePalette.purple, @ViewBuilder content: @escaping () -> Content) {
        self.tint = tint
        self.content = content
    }

    var body: some View {
        content()
            .background {
                ZStack {
                    if reduceTransparency {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Color(red: 0.975, green: 0.977, blue: 0.991))
                    } else {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(.regularMaterial)
                    }

                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    tint.opacity(isHovering ? 0.105 : 0.055),
                                    .white.opacity(isHovering ? 0.18 : 0.10),
                                    BranchSpacePalette.teal.opacity(isHovering ? 0.045 : 0.018)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [.white.opacity(0.94), .white.opacity(0.16), .clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                        .padding(1)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(
                        tint.opacity(
                            contrast == .increased
                                ? 0.42
                                : isHovering ? 0.30 : 0.16
                        ),
                        lineWidth: contrast == .increased ? 1.4 : 1
                    )
            }
            .shadow(color: tint.opacity(isHovering ? 0.12 : 0.055), radius: isHovering ? 24 : 16, y: 11)
            .shadow(color: .black.opacity(isHovering ? 0.055 : 0.035), radius: 5, y: 2)
            .scaleEffect(isHovering && !reduceMotion ? 1.005 : 1)
            .animation(reduceMotion ? nil : BranchSpaceMotion.hover, value: isHovering)
            .onHover { hovering in
                isHovering = hovering
            }
    }
}

struct BranchSpaceSectionHeader: View {
    let eyebrow: String?
    let title: String
    let subtitle: String?
    let systemImage: String?

    init(eyebrow: String? = nil, title: String, subtitle: String? = nil, systemImage: String? = nil) {
        self.eyebrow = eyebrow
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(BranchSpacePalette.purple)
                    .frame(width: 34, height: 34)
                    .background(.purple.opacity(0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 4) {
                if let eyebrow {
                    Text(eyebrow.uppercased())
                        .font(.caption.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(BranchSpacePalette.purple)
                }
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(BranchSpacePalette.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(BranchSpacePalette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct BranchSpaceStatusPill: View {
    let title: String
    let tint: Color
    let systemImage: String?

    init(_ title: String, tint: Color = BranchSpacePalette.teal, systemImage: String? = nil) {
        self.title = title
        self.tint = tint
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
            }
            Text(title)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(tint.opacity(0.12), in: Capsule())
    }
}

struct BranchSpaceMetricCard: View {
    let title: String
    let value: String
    let detail: String?
    let systemImage: String
    let tint: Color
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    var body: some View {
        BranchSpaceGlassCard(tint: tint) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(BranchSpacePalette.muted)
                    Spacer()
                }
                Text(value)
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                    .foregroundStyle(BranchSpacePalette.ink)
                    .contentTransition(.numericText())
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(BranchSpacePalette.muted)
                        .lineLimit(2)
                }
            }
            .padding(17)
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        }
        .opacity(isVisible ? 1 : 0)
        .offset(y: isVisible ? 0 : 12)
        .onAppear {
            if reduceMotion {
                isVisible = true
            } else {
                withAnimation(BranchSpaceMotion.reveal.delay(delay)) {
                    isVisible = true
                }
            }
        }
    }
}

struct BranchSpaceShimmer: View {
    let height: CGFloat
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    init(height: CGFloat = 14, cornerRadius: CGFloat = 7) {
        self.height = height
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.black.opacity(0.065))
            .frame(height: height)
            .overlay {
                GeometryReader { proxy in
                    LinearGradient(
                        colors: [.clear, .white.opacity(0.52), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: proxy.size.width * 0.62)
                    .offset(x: proxy.size.width * phase)
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                    phase = 1.45
                }
            }
    }
}

struct BranchSpaceLoadingState: View {
    let title: String
    let detail: String
    let progress: Double?
    let systemImage: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false
    @State private var rotation = 0.0

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .stroke(BranchSpacePalette.purple.opacity(0.12), lineWidth: 2)
                    .frame(width: 76, height: 76)
                    .scaleEffect(isPulsing ? 1.18 : 0.86)
                    .opacity(isPulsing ? 0.1 : 0.8)
                Circle()
                    .fill(BranchSpacePalette.purple.opacity(0.10))
                    .frame(width: 58, height: 58)
                Image(systemName: systemImage)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(BranchSpacePalette.purple)
                    .rotationEffect(.degrees(rotation))
            }
            Text(title)
                .font(.headline)
                .foregroundStyle(BranchSpacePalette.ink)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(BranchSpacePalette.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            if let progress {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .tint(BranchSpacePalette.purple)
                    .frame(maxWidth: 240)
            }
        }
        .onAppear {
            if reduceMotion {
                isPulsing = true
            } else {
                withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                    isPulsing = true
                }
                withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) {
                    rotation = 360
                }
            }
        }
    }
}

struct BranchSpaceEmptyState: View {
    let title: String
    let detail: String
    let systemImage: String
    let actionTitle: String?
    let action: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    init(title: String, detail: String, systemImage: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(BranchSpacePalette.purple.opacity(0.09))
                    .frame(width: 76, height: 76)
                    .scaleEffect(isPulsing ? 1.08 : 0.94)
                Image(systemName: systemImage)
                    .font(.title2.weight(.medium))
                    .foregroundStyle(BranchSpacePalette.purple)
            }
            Text(title)
                .font(.headline)
                .foregroundStyle(BranchSpacePalette.ink)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(BranchSpacePalette.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .tint(BranchSpacePalette.purple)
                    .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .onAppear {
            if reduceMotion {
                isPulsing = true
            } else {
                withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                    isPulsing = true
                }
            }
        }
    }
}

struct BranchSpaceHoverAction<Content: View>: View {
    let action: () -> Void
    let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    init(action: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.action = action
        self.content = content
    }

    var body: some View {
        Button(action: action) {
            content()
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovering && !reduceMotion ? 1.012 : 1)
        .animation(reduceMotion ? nil : BranchSpaceMotion.hover, value: isHovering)
        .onHover { isHovering = $0 }
    }
}

func branchSpaceFormatBytes(_ bytes: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
}

func branchSpaceActivity(_ date: Date) -> String {
    guard date != .distantPast else { return "No activity" }
    return date.formatted(.relative(presentation: .named))
}

func branchSpaceCompactPath(_ url: URL) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
}
