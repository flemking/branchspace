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
        // Tall enough that General (appearance, scanning, menu bar, terminal, locations) fits without scrolling.
        .frame(width: 540, height: 600)
        .tint(BSColor.accent)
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

            Section {
                ForEach(model.locations, id: \.self) { location in
                    LocationSettingsRow(location: location, canRemove: model.locations.count > 1)
                }
            } header: {
                Text("Locations")
            } footer: {
                HStack {
                    Text("BranchSpace scans these folders and nothing else.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Add Folder…") { model.chooseAdditionalLocations() }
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

    var body: some View {
        HStack(spacing: BSSpacing.s) {
            Image(systemName: "folder").foregroundStyle(.secondary)
            Text(branchSpaceCompactPath(location))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            if !FileManager.default.fileExists(atPath: location.path) {
                Text("Not found").font(.caption).foregroundStyle(BSColor.warning)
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
