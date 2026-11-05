import SwiftUI

/// First run: one button. BranchSpace finds the project folders by itself (only common ones in the home folder, so
/// macOS never asks for permission) and runs the first Smart Scan. Choosing folders by hand stays one click away.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false

    var body: some View {
        ZStack {
            HeroBackdrop()
            VStack(spacing: BSSpacing.xl) {
                Spacer(minLength: BSSpacing.xl)
                HeroEmblem(symbol: "sparkles", isBusy: model.isFindingProjects)
                HeroTitle(
                    title: "Make room for what’s next.",
                    subtitle: "BranchSpace finds build junk, caches and Docker leftovers on your Mac and clears them safely."
                )
                HStack(spacing: BSSpacing.l) {
                    Promise(symbol: "lock.shield", title: "Stays on this Mac")
                    Promise(symbol: "chevron.left.forwardslash.chevron.right", title: "Never touches source")
                    Promise(symbol: "arrow.uturn.backward", title: "Put Back anytime")
                }
                Spacer(minLength: BSSpacing.xl)
                BigRoundButton(title: model.isFindingProjects ? "…" : "Start", isEnabled: !model.isFindingProjects) {
                    model.startFromWelcome()
                }
                .accessibilityIdentifier("choose-projects-folder")
                .accessibilityLabel("Start Smart Scan")
                Button("Choose project folders myself…") { model.chooseRoot() }
                    .buttonStyle(.link)
                    .font(.callout)
                    .disabled(model.isFindingProjects)
                Spacer().frame(height: BSSpacing.m)
            }
            .padding(BSSpacing.xl)
            .opacity(hasAppeared || reduceMotion ? 1 : 0)
            .offset(y: hasAppeared || reduceMotion ? 0 : 14)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(BSMotion.hero.delay(0.1)) { hasAppeared = true }
        }
    }
}

private struct Promise: View {
    let symbol: String
    let title: String

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.callout.weight(.medium))
            .padding(.horizontal, BSSpacing.m)
            .padding(.vertical, BSSpacing.xs + 2)
            .glassEffect(.regular, in: .capsule)
    }
}
