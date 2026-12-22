import SwiftUI

/// The one place a scan's progress lives. Idle, it is a prominent glass Scan button; scanning, the button morphs into
/// a glass capsule with a progress ring and a rolling count, with a cancel button beside it; when the scan lands, it
/// morphs back and shows a checkmark for a moment.
///
/// This is the only view that reads the presenter's fast-changing `scanStatus`.
struct ScanToolbarControl: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass
    @State private var showsDone = false

    var body: some View {
        let status = model.presenter.scanStatus
        GlassEffectContainer(spacing: BSSpacing.s) {
            HStack(spacing: BSSpacing.s) {
                if let status {
                    progressCapsule(status)
                    cancelButton
                } else {
                    scanButton
                }
            }
        }
        .bsAnimation(BSMotion.snappy, value: status == nil)
        .onChange(of: model.lastScannedAt) { old, new in
            guard let new, new > (old ?? .distantPast), !model.isScanning else { return }
            showsDone = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.4))
                withBSAnimation(BSMotion.snappy, reduceMotion: reduceMotion) { showsDone = false }
            }
        }
    }

    private var scanButton: some View {
        Button {
            model.scan()
        } label: {
            Label("Scan", systemImage: showsDone ? "checkmark" : "arrow.clockwise")
                .contentTransition(.symbolEffect(.replace))
                .labelStyle(.titleAndIcon)
        }
        .buttonStyle(.glassProminent)
        .glassEffectID("scan", in: glass)
        .disabled(model.root == nil)
        .help("Scan \(model.root.map { AgentWorktrees.displayName(for: $0) } ?? "the chosen folder") again (⌘R)")
        .accessibilityIdentifier("toolbar-scan")
    }

    private func progressCapsule(_ status: LiveScanStatus) -> some View {
        HStack(spacing: BSSpacing.s) {
            ScanProgressRing(fraction: status.fraction)
            Text(status.shortLabel)
                .font(.callout.weight(.medium))
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .bsAnimation(BSMotion.snappy, value: status.shortLabel)
        }
        .padding(.horizontal, BSSpacing.m)
        .padding(.vertical, BSSpacing.xs + 2)
        .glassEffect(.regular, in: .capsule)
        .glassEffectID("scan", in: glass)
        .help(status.detail)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Scanning")
        .accessibilityValue(status.detail)
    }

    private var cancelButton: some View {
        Button {
            model.cancelScan()
        } label: {
            Image(systemName: "xmark")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        // Neutral glass: cancelling is secondary to the scan, so it never takes the accent.
        .glassEffect(.regular.interactive(), in: .circle)
        .glassEffectID("cancel", in: glass)
        .accessibilityLabel("Cancel Scan")
        .help("Stop scanning and show the previous results (⌘.)")
    }
}
