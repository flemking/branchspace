import AppKit
import SwiftUI
import SafetyEngine

/// The native Settings window (⌘,). This is the only place Settings lives — there is no sidebar page.
/// Every control here changes real behavior; nothing is decorative.
struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettingsTab() }
            Tab("Safety", systemImage: "checkmark.shield") { SafetySettingsTab() }
            Tab("About", systemImage: "info.circle") { AboutSettingsTab() }
        }
        .frame(width: 520)
        .tint(BSColor.accent)
    }
}

// MARK: - General

private struct GeneralSettingsTab: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copiedPath = false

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
                Toggle("Show BranchSpace in the menu bar", isOn: $settings.showsMenuBarExtra)
            } header: {
                Text("Menu Bar")
            } footer: {
                Text("Keeps the recoverable total and Scan Now one click away, even with the window closed.")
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

            Section("Projects folder") {
                folderPath
                if let status = folderStatus {
                    Text(status.text)
                        .font(.caption)
                        .foregroundStyle(status.isWarning ? AnyShapeStyle(BSColor.warning) : AnyShapeStyle(.secondary))
                }
                HStack(spacing: 10) {
                    Button("Change…") { model.chooseRoot() }
                    Button("Reveal in Finder") { revealInFinder() }
                        .disabled(!folderExistsOnDisk)
                    Button(copiedPath ? "Copied" : "Copy Path") { copyPath() }
                        .disabled(model.root == nil)
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var folderPath: some View {
        if let root = model.root {
            Text(branchSpaceCompactPath(root))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        } else {
            Text("No folder selected")
                .foregroundStyle(.secondary)
        }
    }

    private var folderExistsOnDisk: Bool {
        guard let root = model.root else { return false }
        return FileManager.default.fileExists(atPath: root.path)
    }

    private var folderStatus: (text: String, isWarning: Bool)? {
        guard let root = model.root else {
            return ("No folder selected", false)
        }
        if !FileManager.default.fileExists(atPath: root.path) {
            return ("Folder not found", true)
        }
        return nil
    }

    private func revealInFinder() {
        guard let root = model.root else { return }
        NSWorkspace.shared.activateFileViewerSelecting([root])
    }

    private func copyPath() {
        guard let root = model.root else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(root.path, forType: .string)
        withBSAnimation(BSMotion.snappy, reduceMotion: reduceMotion) { copiedPath = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            withBSAnimation(BSMotion.snappy, reduceMotion: reduceMotion) { copiedPath = false }
        }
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

            Section {
                Text("BranchSpace Basic — free forever. Pro is coming soon.")
                Text("Everything runs locally. No account, no telemetry.")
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
