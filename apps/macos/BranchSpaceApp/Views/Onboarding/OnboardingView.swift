import SwiftUI

/// First run: what BranchSpace does, the promises it keeps, and one button that checks the whole Mac.
///
/// The one authored moment: the storage ring sweeps in around the app mark while the mark settles, then the column
/// fades up beneath it. Under Reduce Motion everything is simply there.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false
    @State private var keepsRunning = true

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        // Leaves once the check starts.
        .onDisappear { if keepsRunning, model.root != nil { model.keepRunning() } }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(BSMotion.hero.delay(0.1)) { hasAppeared = true }
        }
    }

    private var content: some View {
            VStack(spacing: BSSpacing.xxl) {
                OnboardingMark(isRevealed: hasAppeared || reduceMotion)

                VStack(spacing: BSSpacing.m) {
                    Text("Make room for what’s next.")
                        .font(.largeTitle.weight(.bold))
                        .bsRounded()
                        .multilineTextAlignment(.center)
                    Text("BranchSpace finds what fills your Mac — idle projects, caches, Docker, old apps — and tells you what’s safe to clean before the disk fills up.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(alignment: .top, spacing: BSSpacing.xl) {
                    Promise(symbol: "lock.shield", title: "Local only", detail: "Your files are never uploaded.")
                    Promise(symbol: "checkmark.shield", title: "Review first", detail: "Source, Git and lockfiles are never touched.")
                    Promise(symbol: "arrow.uturn.backward", title: "Put Back", detail: "Projects and apps go to the Trash first.")
                }

                VStack(alignment: .leading, spacing: BSSpacing.m) {
                    VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                        Text("Checks your whole Mac")
                            .font(.headline)
                        Text("It looks for projects everywhere in your home folder, and at caches, Docker and apps. Nothing is removed until you say so. macOS asks once each for Desktop, Documents and Downloads.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Toggle(isOn: $keepsRunning) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep BranchSpace running").font(.headline)
                        Text("Opens at login, stays in the menu bar, warns you before the disk fills and prunes tool caches on Sundays while your Mac is idle.")
                            .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)

                VStack(spacing: BSSpacing.m) {
                    Button {
                        model.checkWholeMac()
                    } label: {
                        Text("Check My Mac").frame(minWidth: 180)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.extraLarge)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("check-whole-mac")
                    Button("Only look for projects in some folders…") { model.chooseRoot() }
                        .buttonStyle(.link)
                        .accessibilityIdentifier("choose-projects-folder")
                }
            }
            .opacity(hasAppeared || reduceMotion ? 1 : 0)
            .offset(y: hasAppeared || reduceMotion ? 0 : 14)
            .padding(.horizontal, BSSpacing.xxl)
            .padding(.vertical, BSSpacing.xxl)
            .frame(maxWidth: 600)
    }
}

/// The app mark inside a storage ring that sweeps to its recoverable share.
private struct OnboardingMark: View {
    let isRevealed: Bool

    var body: some View {
        ZStack {
            Circle()
                .stroke(.fill.tertiary, lineWidth: 10)
            Circle()
                .trim(from: 0, to: isRevealed ? 0.72 : 0)
                .stroke(BSColor.accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(duration: 1.4, bounce: 0.1).delay(0.25), value: isRevealed)
            BranchSpaceMark(size: 72)
                .keyframeAnimator(initialValue: MarkPose(), trigger: isRevealed) { content, pose in
                    content
                        .scaleEffect(pose.scale)
                        .rotationEffect(.degrees(pose.tilt))
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        SpringKeyframe(1.08, duration: 0.35, spring: .snappy)
                        SpringKeyframe(1, duration: 0.5, spring: .smooth)
                    }
                    KeyframeTrack(\.tilt) {
                        CubicKeyframe(-6, duration: 0.25)
                        SpringKeyframe(0, duration: 0.6, spring: .bouncy)
                    }
                }
        }
        .frame(width: 128, height: 128)
        .accessibilityHidden(true)
    }
}

private struct MarkPose {
    var scale: CGFloat = 1
    var tilt: Double = 0
}

private struct Promise: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: BSSpacing.xs + 2) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(BSColor.accent)
                .frame(height: 28)
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
