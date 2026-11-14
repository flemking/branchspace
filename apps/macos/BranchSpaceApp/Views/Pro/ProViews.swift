import AppKit
import SwiftUI
import BranchSpaceModels

// MARK: - Badge

/// A small "PRO" capsule next to a control that needs Pro.
struct ProBadge: View {
    var body: some View {
        Text("PRO")
            .font(.caption2.weight(.bold))
            .bsRounded()
            .foregroundStyle(BSColor.accent)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(BSColor.accent.opacity(0.14), in: Capsule())
            .accessibilityLabel("Requires BranchSpace Pro")
    }
}

// MARK: - Wake button

/// "Wake": reinstall this worktree's dependencies from here (Pro). Free keeps the copyable command above it.
struct WakeButton: View {
    @Environment(AppModel.self) private var model
    let project: ProjectRecord

    var body: some View {
        Button {
            model.wake(project)
        } label: {
            HStack(spacing: BSSpacing.xs) {
                Label("Wake", systemImage: "sunrise")
                if !model.isPro { ProBadge() }
            }
        }
        .controlSize(.small)
        .help("Reinstall dependencies from the lockfile, with the log in view")
    }
}

// MARK: - Paywall

/// What someone sees when they reach for a Pro feature: that feature first, everything Pro includes, the one-time
/// price, and a way to enter a key they already have. "Not Now" always works, and Free keeps every safety feature.
struct PaywallView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let gate: ProGate
    @State private var isEnteringKey = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: BSSpacing.l) {
                    header
                    VStack(alignment: .leading, spacing: BSSpacing.s) {
                        ForEach(ProGate.included, id: \.title) { item in
                            HStack(alignment: .firstTextBaseline, spacing: BSSpacing.s) {
                                Image(systemName: item.symbol)
                                    .foregroundStyle(BSColor.accent)
                                    .frame(width: 22)
                                Text(item.title).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .font(.callout)
                    Text("Reviews, Trash-first cleanup, Put Back and receipts stay free forever.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if gate == .oneClickCleanUp {
                        Button("Choose worktrees yourself instead — free") {
                            model.worktreeFilter = .dormant
                            model.selection = .worktrees
                            dismiss()
                        }
                        .buttonStyle(.link)
                        .font(.subheadline)
                    }
                    if isEnteringKey {
                        LicenseKeyForm()
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(BSSpacing.xl)
            }
            .scrollBounceBehavior(.basedOnSize)
            .fixedSize(horizontal: false, vertical: true)
            footer
        }
        .frame(width: 520)
        .bsAnimation(BSMotion.snappy, value: isEnteringKey)
        .onAppear { if gate == .upgrade { isEnteringKey = true } }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: BSSpacing.m) {
            ZStack {
                RoundedRectangle(cornerRadius: BSRadius.surface, style: .continuous)
                    .fill(BSColor.accent.gradient)
                    .frame(width: 48, height: 48)
                Image(systemName: gate.symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: BSSpacing.xs) {
                HStack(spacing: BSSpacing.s) {
                    Text("BranchSpace Pro").font(.subheadline.weight(.semibold)).foregroundStyle(BSColor.accent)
                    ProBadge()
                }
                Text(gate.title)
                    .font(.title2.weight(.semibold))
                    .bsRounded()
                    .fixedSize(horizontal: false, vertical: true)
                Text(gate.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: BSSpacing.s) {
            Button("Not Now") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Spacer()
            if !isEnteringKey {
                Button("I Have a Key") { isEnteringKey = true }
            }
            Button("Buy Pro — \(LicenseConfiguration.price)") { model.buyPro() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
        .padding(BSSpacing.l)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - License key

/// Paste a key, activate it. Used in the paywall and in Settings → License.
struct LicenseKeyForm: View {
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var error: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.s) {
            HStack(spacing: BSSpacing.s) {
                TextField("License key", text: $key, prompt: Text("XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX"))
                    .textFieldStyle(.roundedBorder)
                    .font(.callout.monospaced())
                    .focused($isFocused)
                    .onSubmit(activate)
                    .disabled(model.license.isWorking)
                if model.license.isWorking {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Activate", action: activate)
                        .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(BSColor.warning)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Your key is in the purchase email. Activating sends only the key and this Mac's name to the license server.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { isFocused = true }
    }

    private func activate() {
        let key = key
        error = nil
        Task { @MainActor in
            do {
                try await model.activateLicense(key)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: - Wake

/// Reinstalls one worktree's dependencies from its lockfile, with the package manager's log streaming in.
struct WakeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let session: WakeSession

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: BSSpacing.s) {
                Text("Wake \(session.projectName)")
                    .font(.title2.weight(.semibold))
                    .bsRounded()
                Text("Reinstalls dependencies from the lockfile, with install scripts disabled.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !session.codeHooks.isEmpty {
                    Label {
                        Text("This project's settings can still run code during the install: \(session.codeHooks.joined(separator: ", ")). Only wake it if you trust where it came from.")
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    .font(.callout)
                    .foregroundStyle(BSColor.warning)
                }
                CommandField(command: session.plan.displayCommand)
                Text(branchSpaceCompactPath(session.plan.workingDirectory))
                    .bsPath()
                    .foregroundStyle(.secondary)
            }
            .padding(BSSpacing.xl)

            ScrollViewReader { proxy in
                ScrollView {
                    Text(session.log.isEmpty ? "The install log appears here." : session.log)
                        .font(.caption.monospaced())
                        .foregroundStyle(session.log.isEmpty ? .secondary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(BSSpacing.m)
                    Color.clear.frame(height: 1).id("end")
                }
                .background(.fill.quaternary)
                .onChange(of: session.log) { proxy.scrollTo("end", anchor: .bottom) }
            }
            .frame(minHeight: 220)

            HStack(spacing: BSSpacing.s) {
                status
                Spacer()
                switch session.state {
                case .running:
                    Button("Stop") { session.cancel() }
                case .ready:
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button(session.codeHooks.isEmpty ? "Wake" : "Wake Anyway") { session.start() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                case .failed, .cancelled:
                    Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("Try Again") { session.start() }
                case .succeeded:
                    Button("Done") { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
            .padding(BSSpacing.l)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
        .frame(width: 620, height: 560)
        .interactiveDismissDisabled(session.isRunning)
    }

    @ViewBuilder
    private var status: some View {
        switch session.state {
        case .ready:
            EmptyView()
        case .running:
            HStack(spacing: BSSpacing.s) {
                ProgressView().controlSize(.small)
                Text("Installing…").foregroundStyle(.secondary)
            }
        case .succeeded:
            Label("Dependencies are back.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(BSColor.active)
        case .failed(let reason):
            Label(reason, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(BSColor.warning)
                .lineLimit(2)
        case .cancelled:
            Label("Stopped.", systemImage: "stop.circle").foregroundStyle(.secondary)
        }
    }
}
