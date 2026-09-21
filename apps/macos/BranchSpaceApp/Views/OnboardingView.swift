import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false
    @State private var iconPulse = false

    var body: some View {
        ZStack {
            OnboardingBackdrop(pulse: iconPulse, reduceMotion: reduceMotion)

            ScrollView {
                VStack(spacing: 26) {
                    ZStack {
                        Circle()
                            .fill(.purple.opacity(0.12))
                            .frame(width: 148, height: 148)
                            .blur(radius: iconPulse ? 18 : 10)
                        Circle()
                            .fill(.purple.opacity(0.16))
                            .frame(width: 132, height: 132)
                        Image(systemName: "externaldrive.badge.timemachine")
                            .font(.system(size: 54, weight: .medium))
                            .foregroundStyle(.purple)
                    }
                    .scaleEffect(iconPulse ? 1.02 : 0.98)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 2.4).repeatForever(autoreverses: true), value: iconPulse)

                    VStack(spacing: 10) {
                        Text("Make room for what’s next.")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .multilineTextAlignment(.center)
                        Text("BranchSpace scans your development projects locally, understands Git worktrees, and helps you reclaim rebuildable storage safely.")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 600)
                    }

                    VStack(alignment: .leading, spacing: 13) {
                        TrustRow(icon: "lock.shield", title: "Local by default", detail: "Your projects and filenames never leave this Mac.")
                        TrustRow(icon: "chevron.left.forwardslash.chevron.right", title: "Source stays safe", detail: "Source, Git history, branches, lockfiles, and environment files are protected.")
                        TrustRow(icon: "arrow.clockwise", title: "Restore when ready", detail: "Every action explains what changed and how to wake the project again.")
                    }
                    .frame(maxWidth: 560)

                    VStack(spacing: 14) {
                        Text("Where do you keep your projects?")
                            .font(.headline)
                        Text("Choose a suggested folder or browse anywhere on this Mac.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("macOS may ask once for access. BranchSpace only reads the folder you choose.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        if let recommended = model.suggestedLocations.first {
                            RecommendedLocationCard(location: recommended) {
                                model.chooseRoot(startingAt: recommended.url)
                            }

                            if model.suggestedLocations.count > 1 {
                                Text("Other common project roots")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 4)

                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], spacing: 12) {
                                    ForEach(Array(model.suggestedLocations.dropFirst())) { location in
                                        SuggestedLocationCard(location: location) {
                                            model.chooseRoot(startingAt: location.url)
                                        }
                                    }
                                }
                            }
                        } else {
                            Text("No common project folders were found yet.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: 560)
                    .padding(.top, 4)

                    Button("Choose My Projects Folder") { model.chooseRoot() }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .controlSize(.large)
                        .tint(BranchSpacePalette.purple)
                        .accessibilityIdentifier("choose-projects-folder")

                    Text("You can add more scan locations later in Settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 54)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .opacity(isVisible ? 1 : 0)
                .offset(y: isVisible ? 0 : 18)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
        .onAppear {
            if reduceMotion {
                isVisible = true
                iconPulse = true
            } else {
                withAnimation(.spring(response: 0.7, dampingFraction: 0.86)) {
                    isVisible = true
                }
                iconPulse = true
            }
        }
    }
}

private struct RecommendedLocationCard: View {
    let location: SuggestedLocation
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 15) {
                Image(systemName: location.systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(
                        LinearGradient(
                            colors: [.purple, .blue],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text("Suggested starting point")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.purple)
                        .textCase(.uppercase)
                        .tracking(0.8)
                    Text(location.title)
                        .font(.headline)
                    Text(location.displayPath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(location.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 10)

                Image(systemName: "arrow.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.purple)
                    .frame(width: 32, height: 32)
                    .background(.purple.opacity(0.11), in: Circle())
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .stroke(isHovering ? .purple.opacity(0.55) : .purple.opacity(0.22), lineWidth: 1)
            }
            .shadow(color: .purple.opacity(isHovering ? 0.16 : 0.07), radius: isHovering ? 22 : 11, y: 8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Use suggested \(location.title) folder")
        .accessibilityHint("Open the folder picker at \(location.displayPath)")
        .accessibilityIdentifier("recommended-location-\(location.title.lowercased())")
        .scaleEffect(isHovering && !reduceMotion ? 1.012 : 1)
        .onHover { hovering in
            if reduceMotion {
                isHovering = hovering
            } else {
                withAnimation(.easeOut(duration: 0.18)) { isHovering = hovering }
            }
        }
    }
}

private struct OnboardingBackdrop: View {
    let pulse: Bool
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(.purple.opacity(0.13))
                .frame(width: 380, height: 380)
                .blur(radius: 100)
                .offset(x: pulse ? 250 : 210, y: pulse ? -220 : -180)
            Circle()
                .fill(.blue.opacity(0.08))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(x: pulse ? -300 : -260, y: pulse ? 250 : 220)
        }
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 4.6).repeatForever(autoreverses: true),
            value: pulse
        )
        .allowsHitTesting(false)
    }
}

private struct TrustRow: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.purple)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

private struct SuggestedLocationCard: View {
    let location: SuggestedLocation
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: location.systemImage)
                    .font(.headline)
                    .foregroundStyle(.purple)
                    .frame(width: 28, height: 28)
                    .background(.purple.opacity(0.13), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(location.title)
                        .font(.subheadline.weight(.semibold))
                    Text(location.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isHovering ? .purple.opacity(0.55) : .white.opacity(0.10), lineWidth: 1)
            }
            .shadow(color: .black.opacity(isHovering ? 0.16 : 0.06), radius: isHovering ? 18 : 8, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Use \(location.title) folder")
        .accessibilityHint("Scan this folder locally")
        .accessibilityIdentifier("suggested-location-\(location.title.lowercased())")
        .scaleEffect(isHovering ? 1.015 : 1)
        .onHover { hovering in
            if reduceMotion {
                isHovering = hovering
            } else {
                withAnimation(.easeOut(duration: 0.18)) { isHovering = hovering }
            }
        }
    }
}
