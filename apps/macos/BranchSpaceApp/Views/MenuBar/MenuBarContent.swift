import AppKit
import SwiftUI
import ProServices

/// The menu bar item's label: the disk icon, and how much is left once the disk is low (or when pinned).
struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let watcher = model.diskWatcher
        if let storage = watcher.storage, watcher.level != .ok || model.settings.pinsFreeSpaceInMenuBar {
            HStack(spacing: 3) {
                Image(systemName: symbol(for: watcher.level))
                Text(branchSpaceFormatBytes(storage.availableBytes)).monospacedDigit()
            }
            .accessibilityLabel("\(branchSpaceFormatBytes(storage.availableBytes)) free on your disk")
        } else {
            Image(systemName: "externaldrive.badge.timemachine")
        }
    }

    private func symbol(for level: DiskLevel) -> String {
        switch level {
        case .ok: "externaldrive"
        case .low: "externaldrive.badge.exclamationmark"
        case .critical, .emergency: "externaldrive.badge.xmark"
        }
    }
}

/// The menu bar window: how much disk is left and what could be freed, then (with Pro's companion on) what's
/// recoverable in worktrees and Scan Now.
struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let showsCompanion = model.isPro && model.settings.showsMenuBarExtra
        VStack(alignment: .leading, spacing: BSSpacing.m) {
            HStack(spacing: BSSpacing.s) {
                BranchSpaceMark(size: 22)
                Text("BranchSpace").font(.headline)
                Spacer()
                if let status = model.presenter.scanStatus {
                    ScanProgressRing(fraction: status.fraction, size: 14, lineWidth: 2)
                        .help(status.detail)
                }
            }

            diskSection

            if showsCompanion {
                Divider()
                companionSection
            }

            Divider()

            VStack(spacing: BSSpacing.s) {
                let low = model.diskWatcher.level != .ok
                let ready = model.readyToCleanBytes
                if ready > 0 {
                    Button {
                        model.openMyMac()
                        model.cleanUpMac()
                    } label: {
                        Text("Clean Up \(branchSpaceFormatBytes(ready))").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(low ? BSColor.danger : BSColor.accent)
                    .help("Clean everything that rebuilds by itself — caches, old builds, Docker leftovers")
                    Button {
                        model.openRelief()
                    } label: {
                        Text(freeSpaceTitle).frame(maxWidth: .infinity)
                    }
                } else {
                    Button {
                        model.openRelief()
                    } label: {
                        Text(freeSpaceTitle).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(low ? BSColor.danger : BSColor.accent)
                }
                Button {
                    openMainWindow()
                } label: {
                    Text("Open BranchSpace").frame(maxWidth: .infinity)
                }
                if showsCompanion {
                    Button {
                        model.scan()
                    } label: {
                        Text(model.isScanning ? "Scanning…" : "Scan Now").frame(maxWidth: .infinity)
                    }
                    .disabled(model.root == nil || model.isScanning)
                }
            }
            .controlSize(.large)

            HStack {
                Button("Settings…") {
                    NSApp.activate()
                    openSettings()
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(BSSpacing.l)
        .frame(width: 290)
        .tint(BSColor.accent)
    }

    // MARK: Disk

    @ViewBuilder
    private var diskSection: some View {
        let watcher = model.diskWatcher
        if let storage = watcher.storage {
            VStack(alignment: .leading, spacing: BSSpacing.xs) {
                Text(branchSpaceFormatBytes(storage.availableBytes))
                    .font(.title.weight(.semibold))
                    .bsRounded()
                    .monospacedDigit()
                    .foregroundStyle(color(for: watcher.level))
                Text("free of \(branchSpaceFormatBytes(storage.totalBytes))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let eta = watcher.burnRate?.timeUntilFull {
                    Label("Full in \(DiskAlerts.duration(eta)) at this rate", systemImage: "hourglass")
                        .font(.subheadline)
                        .foregroundStyle(BSColor.danger)
                }
                if let last = model.lastAutoPrune, last.outcome.freedBytes > 0 {
                    Text("Last auto-prune freed \(branchSpaceFormatBytes(last.outcome.freedBytes)) \(last.at.formatted(.relative(presentation: .named)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            Text("Checking your disk…").font(.callout).foregroundStyle(.secondary)
        }
    }

    private var freeSpaceTitle: String {
        let batch = model.reliefSuggestions.filter(\.runsInBatch)
        let bytes = ReliefPlanner.selectedBytes(batch, selection: ReliefPlanner.defaultSelection(batch))
        return bytes > 0 ? "Free up to \(branchSpaceFormatBytes(bytes))…" : "Free Space Now…"
    }

    private func color(for level: DiskLevel) -> Color {
        switch level {
        case .ok: BSColor.accent
        case .low: BSColor.warning
        case .critical, .emergency: BSColor.danger
        }
    }

    // MARK: Pro companion

    @ViewBuilder
    private var companionSection: some View {
        let totals = model.presenter.snapshot.totals
        if model.root == nil {
            Text("Choose your projects folder to get started.")
                .font(.callout)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                HStack(spacing: BSSpacing.xs) {
                    SizeLabel(bytes: totals.reclaimableBytes)
                        .font(.title3.weight(.semibold))
                        .bsRounded()
                        .foregroundStyle(BSColor.accent)
                    Text("recoverable in worktrees").font(.subheadline).foregroundStyle(.secondary)
                }
                Text(lastScanLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var lastScanLine: String {
        if model.isScanning { return "Scanning \(model.root?.lastPathComponent ?? "")…" }
        guard let scannedAt = model.lastScannedAt else { return "Not scanned yet" }
        return "\(model.root?.lastPathComponent ?? "") · scanned \(scannedAt.formatted(.relative(presentation: .named)))"
    }

    private func openMainWindow() {
        openWindow(id: "main")
        NSApp.activate()
    }
}
