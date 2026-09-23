import AppKit
import SwiftUI

/// The menu bar window: what's recoverable, when BranchSpace last looked, and the two things you'd do from here.
struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let totals = model.presenter.snapshot.totals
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

            if model.root == nil {
                Text("Choose your projects folder to get started.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                    SizeLabel(bytes: totals.reclaimableBytes)
                        .font(.title.weight(.semibold))
                        .bsRounded()
                        .foregroundStyle(BSColor.accent)
                    Text(totals.dormantReclaimableCount > 0
                        ? "recoverable · \(totals.dormantReclaimableCount) dormant worktree\(totals.dormantReclaimableCount == 1 ? "" : "s")"
                        : "recoverable")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Text(lastScanLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(spacing: BSSpacing.s) {
                Button {
                    openMainWindow()
                } label: {
                    Text("Open BranchSpace").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    model.scan()
                } label: {
                    Text(model.isScanning ? "Scanning…" : "Scan Now").frame(maxWidth: .infinity)
                }
                .disabled(model.root == nil || model.isScanning)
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
        .frame(width: 280)
        .tint(BSColor.accent)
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
