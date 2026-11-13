import AppKit
import SwiftUI
import SafetyEngine

/// The native Settings window (⌘,). This is the only place Settings lives — there is no sidebar page.
/// Every control here changes real behavior; nothing is decorative.
struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettingsTab() }
            Tab("Disk", systemImage: "externaldrive.badge.exclamationmark") { DiskSettingsTab() }
            Tab("Safety", systemImage: "checkmark.shield") { SafetySettingsTab() }
            Tab("License", systemImage: "key") { LicenseSettingsTab() }
            Tab("About", systemImage: "info.circle") { AboutSettingsTab() }
        }
        // Tall enough that General (appearance, scanning, menu bar, terminal, locations) fits without scrolling.
        .frame(width: 540, height: 600)
        .tint(BSColor.accent)
    }
}

// MARK: - Disk

/// Watching free space: when to warn, what runs by itself, and staying available with the window closed.
private struct DiskSettingsTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings

        Form {
            Section {
                Toggle("Watch free space and warn before the disk fills", isOn: $settings.watchesDisk)
                Toggle("Open BranchSpace when I log in", isOn: Binding(
                    get: { settings.opensAtLogin },
                    set: { settings.setOpensAtLogin($0) }
                ))
                .disabled(!settings.watchesDisk)
                if let problem = settings.loginItemProblem {
                    Text(problem).font(.caption).foregroundStyle(BSColor.warning)
                }
            } header: {
                Text("Watch")
            } footer: {
                Text("Free. BranchSpace keeps running in the background after you close the window, checks free space every few minutes (more often when it's low) and tells you before you run out.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Stepper(value: $settings.lowThresholdGB, in: 5...200, step: 5) {
                    LabeledContent("Warn me below", value: "\(Int(settings.lowThresholdGB)) GB")
                }
                Stepper(value: $settings.criticalThresholdGB, in: 2...100, step: 1) {
                    LabeledContent("Act below", value: "\(Int(settings.criticalThresholdGB)) GB")
                }
                Button("Reset to defaults") {
                    settings.lowThresholdGB = AppSettings.defaultLowThresholdGB
                    settings.criticalThresholdGB = AppSettings.defaultCriticalThresholdGB
                }
                .disabled(settings.lowThresholdGB == AppSettings.defaultLowThresholdGB && settings.criticalThresholdGB == AppSettings.defaultCriticalThresholdGB)
            } header: {
                Text("Thresholds")
            } footer: {
                Text("On small disks the limits are capped at 10% and 4% of the disk.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .disabled(!settings.watchesDisk)

            Section {
                Toggle(isOn: $settings.autoPrunes) {
                    HStack(spacing: BSSpacing.xs) {
                        Text("Run safe cache prunes automatically when the disk is almost full")
                        if !model.isPro { ProBadge() }
                    }
                }
                .disabled(!model.isPro || !settings.watchesDisk)
                Toggle("Show free space in the menu bar all the time", isOn: $settings.pinsFreeSpaceInMenuBar)
                    .disabled(!settings.watchesDisk)
                Toggle("Measure my whole Mac in the background", isOn: $settings.smartScan)
                Toggle("Tell me when there's a lot that's safe to clean", isOn: $settings.cleanupReminders)
                    .disabled(!settings.smartScan)
                Toggle("Show what's safe to clean on the Dock icon", isOn: $settings.showsCleanupBadge)
            } header: {
                Text("Automatic")
            } footer: {
                VStack(alignment: .leading, spacing: BSSpacing.xs) {
                    Text("Only these run by themselves, each at most once every six hours, and never while the tool is running: uv cache prune, npm cache verify, pnpm store prune, brew cleanup, go clean -cache, and Docker's build cache and untagged images. Everything else — folders, unused images, the Trash — waits for you.")
                    if !model.isPro { Text("Automatic prunes are part of BranchSpace Pro — see the License tab.") }
                    if let last = model.lastAutoPrune {
                        Text("Last run \(last.at.formatted(.relative(presentation: .named))): freed \(branchSpaceFormatBytes(last.outcome.freedBytes)).")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - General

private struct GeneralSettingsTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings

        Form {
            Section("Appearance") {
                Picker("Appearance", selection: $settings.appearance) {
                    ForEach(AppSettings.Appearance.allCases) { appearance in
                        Text(appearance.displayName).tag(appearance)
                    }
                }
            }

            Section("Scanning") {
                Toggle("Scan on launch", isOn: $settings.scanOnLaunch)
            }
            Section {
                Toggle(isOn: $settings.showsMenuBarExtra) {
                    HStack(spacing: BSSpacing.xs) {
                        Text("Show BranchSpace in the menu bar")
                        if !model.isPro { ProBadge() }
                    }
                }
                .disabled(!model.isPro)
            } header: {
                Text("Menu Bar")
            } footer: {
                Text(model.isPro
                    ? "Keeps the recoverable total and Scan Now one click away, even with the window closed."
                    : "Part of BranchSpace Pro — see the License tab.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Terminal") {
                Picker("Open terminal using", selection: $settings.terminalBundleID) {
                    ForEach(model.settings.installedTerminals) { terminal in
                        Text(terminal.displayName).tag(terminal.bundleID)
                    }
                }
            }

            Section {
                let locked = Set(model.lockedLocations)
                ForEach(model.locations, id: \.self) { location in
                    LocationSettingsRow(location: location, canRemove: model.locations.count > 1, isLocked: locked.contains(location))
                }
            } header: {
                Text("Locations")
            } footer: {
                HStack {
                    Text(model.isPro
                        ? "BranchSpace scans these folders and nothing else."
                        : "Free scans the first folder. Pro scans them all.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Add Folder…") { model.chooseAdditionalLocations() }
                        .disabled(!model.isPro)
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// One scanned folder: its path, Reveal in Finder, and Remove (the last folder can't be removed).
private struct LocationSettingsRow: View {
    @Environment(AppModel.self) private var model
    let location: URL
    let canRemove: Bool
    var isLocked = false

    var body: some View {
        HStack(spacing: BSSpacing.s) {
            Image(systemName: isLocked ? "lock" : "folder").foregroundStyle(.secondary)
            Text(AgentWorktrees.agent(for: location) != nil
                ? "\(AgentWorktrees.displayName(for: location)) — \(branchSpaceCompactPath(location))"
                : branchSpaceCompactPath(location))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            if !FileManager.default.fileExists(atPath: location.path) {
                Text("Not found").font(.caption).foregroundStyle(BSColor.warning)
            } else if isLocked {
                ProBadge()
            }
            Spacer()
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([location])
            } label: {
                Image(systemName: "arrow.right.circle")
            }
            .buttonStyle(.borderless)
            .help("Reveal in Finder")
            .accessibilityLabel("Reveal \(location.lastPathComponent) in Finder")
            Button {
                model.removeLocation(location)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .disabled(!canRemove || model.isScanning)
            .help(canRemove ? "Stop scanning this folder" : "BranchSpace needs at least one folder")
            .accessibilityLabel("Stop scanning \(location.lastPathComponent)")
        }
    }
}

// MARK: - License

/// Free or Pro on this Mac: activate a key, see what's active, or free this Mac's activation for another one.
private struct LicenseSettingsTab: View {
    @Environment(AppModel.self) private var model
    @State private var error: String?

    var body: some View {
        Form {
            if model.license.isEarlyAccess && model.license.license == nil {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                            Text("Early access").font(.headline)
                            Text("Every Pro feature is free until BranchSpace Pro goes on sale. After that, Pro is \(LicenseConfiguration.price) once, and Free keeps everything it has today.")
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } icon: {
                        Image(systemName: "gift.fill").foregroundStyle(BSColor.accent).font(.title2)
                    }
                }
            } else if let license = model.license.license {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                            Text("BranchSpace Pro is active").font(.headline)
                            Text("Thank you for supporting BranchSpace.").foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(BSColor.accent).font(.title2)
                    }
                }
                Section("License") {
                    if let name = license.customerName, !name.isEmpty { LabeledContent("Name", value: name) }
                    if let email = license.customerEmail, !email.isEmpty { LabeledContent("Email", value: email) }
                    LabeledContent("Key", value: license.maskedKey).monospacedDigit()
                    LabeledContent("Activated", value: license.activatedAt.formatted(date: .abbreviated, time: .omitted))
                }
                Section {
                    HStack {
                        Button("Deactivate This Mac…", role: .destructive) { deactivate() }
                            .disabled(model.license.isWorking)
                        if model.license.isWorking { ProgressView().controlSize(.small) }
                    }
                    if let error {
                        Text(error).font(.caption).foregroundStyle(BSColor.warning)
                    }
                } footer: {
                    Text("Frees this Mac's activation so you can use your key on another Mac. BranchSpace returns to Free here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    VStack(alignment: .leading, spacing: BSSpacing.s) {
                        HStack(spacing: BSSpacing.s) {
                            Text("BranchSpace Pro").font(.headline)
                            ProBadge()
                            Spacer()
                            Text("\(LicenseConfiguration.price) once").font(.headline).bsRounded().foregroundStyle(BSColor.accent)
                        }
                        ForEach(ProGate.included, id: \.title) { item in
                            Label(item.title, systemImage: item.symbol)
                                .font(.callout)
                        }
                    }
                    Button("Buy BranchSpace Pro") { model.buyPro() }
                        .buttonStyle(.borderedProminent)
                } footer: {
                    Text("Free keeps scanning one folder, choosing worktrees to clean, Put Back and receipts — forever.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("Already bought Pro?") {
                    LicenseKeyForm()
                    Link("Find my license key", destination: model.license.configuration.ordersURL)
                        .font(.callout)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func deactivate() {
        error = nil
        Task { @MainActor in
            do {
                try await model.deactivateLicense()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// "BranchSpace Pro" or "BranchSpace Free", for the About tab.
private struct AboutEditionLine: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Text(model.license.isEarlyAccess && model.license.license == nil
            ? "Early access — every feature is free until Pro goes on sale."
            : model.isPro ? "BranchSpace Pro — thank you." : "BranchSpace Free — free forever. Pro is \(LicenseConfiguration.price) once.")
    }
}

// MARK: - Safety

private struct SafetySettingsTab: View {
    var body: some View {
        Form {
            Section("Never touched") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("• Source code and project configuration")
                    Text("• Git history, branches and worktree metadata")
                    Text("• Lockfiles")
                    Text("• Environment files (.env*)")
                    Text("• Anything outside the chosen folder")
                    Text("• Symbolic links")
                }
                .font(.callout)
            }

            Section("Cleaned only when safe") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tierANames)
                        .font(.callout)
                    Text("Also cleaned, but only when your .gitignore marks them as generated:")
                        .font(.callout)
                    Text(tierBNames)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Before anything changes") {
                Text(
                    "You review every folder first. Files tracked by Git are never included. " +
                    "Projects in use by a running process are skipped. Every cleanup keeps a receipt " +
                    "in History. Items go to the Trash — disk space returns when the Trash is emptied."
                )
                .font(.callout)
            }
        }
        .formStyle(.grouped)
    }

    private var tierANames: String {
        GeneratedDataRules.builtIn
            .filter { $0.tier == .dependenciesAndFrameworkCaches }
            .map(\.name)
            .joined(separator: ", ")
    }

    private var tierBNames: String {
        GeneratedDataRules.builtIn
            .filter { $0.tier == .buildOutputs }
            .map(\.name)
            .joined(separator: ", ")
    }
}

// MARK: - About

private struct AboutSettingsTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    Image(nsImage: NSApplication.shared.applicationIconImage)
                        .resizable()
                        .frame(width: 64, height: 64)
                    Text("BranchSpace")
                        .font(.title3.weight(.semibold))
                        .bsRounded()
                    Text(versionString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }

            UpdatesSection()

            Section {
                LabeledContent("Questions, ideas or a problem?") {
                    Button("Send Feedback…") { model.sendFeedback() }
                }
            } footer: {
                Text("Opens an email to the developer in your mail app, with your BranchSpace and macOS versions. You write it; nothing is sent automatically.")
            }

            Section {
                AboutEditionLine()
                Text("Everything runs locally. No account, no telemetry. BranchSpace only goes online to check for updates and, with Pro, to activate your license — never with anything about your projects.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var versionString: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "Version \(short) (\(build))"
    }
}

/// Sparkle's two switches and a manual check. Updates are signed with the EdDSA key in Info.plist and verified first.
private struct UpdatesSection: View {
    @Environment(Updater.self) private var updater

    var body: some View {
        @Bindable var updater = updater
        Section {
            Toggle("Check for updates automatically", isOn: $updater.checksAutomatically)
            Toggle("Download and install updates automatically", isOn: $updater.downloadsAutomatically)
                .disabled(!updater.checksAutomatically || !updater.allowsAutomaticDownloads)
            LabeledContent {
                Button("Check Now") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            } label: {
                Text(updater.lastCheck.map { "Last checked \($0.formatted(.relative(presentation: .named)))" } ?? "Not checked yet")
            }
        } header: {
            Text("Updates")
        } footer: {
            Text(updater.isAvailable
                 ? "New versions are checked daily. Installing one is a single click, or happens by itself when BranchSpace quits if automatic install is on."
                 : "Updates are off in development builds. Run with BRANCHSPACE_UPDATES=1 to try them.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .disabled(!updater.isAvailable)
        .onAppear { updater.refreshLastCheck() }
    }
}
