import SwiftUI

/// First run: what BranchSpace does, the promises it keeps, and where your projects live.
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
        // Leaves once a folder is chosen.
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
                        Text("Where do you keep your projects?")
                            .font(.headline)
                        Text("Pick one or several folders. BranchSpace only reads what you choose, and macOS may ask once for access.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if !model.suggestedLocations.isEmpty {
                        LocationList(locations: model.suggestedLocations)
                    }
                }

                Toggle(isOn: $keepsRunning) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep BranchSpace running").font(.headline)
                        Text("Opens at login, stays in the menu bar, warns you before the disk fills and prunes tool caches on Sundays while your Mac is idle.")
                            .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)

                Button {
                    model.chooseRoot()
                } label: {
                    Text("Choose Folders…").frame(minWidth: 180)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.extraLarge)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("choose-projects-folder")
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

/// Common project folders, as a grouped list. Choosing one opens the folder picker there.
private struct LocationList: View {
    @Environment(AppModel.self) private var model
    let locations: [SuggestedLocation]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(locations.enumerated()), id: \.element.id) { index, location in
                if index > 0 { Divider().padding(.leading, 52) }
                LocationRow(location: location, isSuggested: index == 0) {
                    model.chooseRoot(startingAt: location.url)
                }
            }
        }
        .quietSurface()
        .clipShape(RoundedRectangle(cornerRadius: BSRadius.surface, style: .continuous))
    }
}

private struct LocationRow: View {
    let location: SuggestedLocation
    let isSuggested: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: BSSpacing.m) {
                Image(systemName: location.systemImage)
                    .font(.title3)
                    .foregroundStyle(BSColor.accent)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                    HStack(spacing: BSSpacing.s) {
                        Text(location.title).fontWeight(.medium)
                        if isSuggested {
                            Text("Suggested")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(BSColor.accent)
                                .padding(.horizontal, BSSpacing.xs + 2)
                                .padding(.vertical, 1)
                                .background(BSColor.accent.opacity(0.14), in: Capsule())
                        }
                    }
                    Text(location.displayPath)
                        .font(.subheadline.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if location.requiresPermission {
                        Text("macOS will ask for permission")
                            .font(.caption)
                            .foregroundStyle(BSColor.warning)
                    }
                }
                Spacer(minLength: BSSpacing.s)
                Image(systemName: "chevron.right")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, BSSpacing.m)
            .padding(.vertical, BSSpacing.s + 2)
            .contentShape(Rectangle())
            .background {
                if isHovering { Rectangle().fill(.fill.quaternary) }
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("Use the \(location.title) folder")
        .accessibilityHint("Opens the folder picker at \(location.displayPath)")
        .accessibilityIdentifier("suggested-location-\(location.title.lowercased())")
    }
}
