import SwiftUI
import BranchSpaceModels

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var filter: HistoryFilter = .all
    @State private var expandedIDs: Set<String> = []

    private var visibleReceipts: [CleanupReceipt] {
        model.receipts.filter { receipt in
            switch filter {
            case .all: return true
            case .completed: return receipt.status == .completed
            case .attention: return receipt.needsAttention
            }
        }
    }

    /// Put-back receipts don't count: their folders are back on disk.
    private var recoveredBytes: UInt64 {
        model.receipts.filter { $0.status != .reverted }.reduce(0) { $0 + $1.estimatedBytes }
    }

    var body: some View {
        ZStack {
            BranchSpaceCanvas()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    BranchSpaceReveal {
                        HStack(alignment: .firstTextBaseline) {
                            BranchSpaceSectionHeader(
                                eyebrow: "Local record",
                                title: "Activity",
                                subtitle: "A transparent record of what BranchSpace changed and what can be restored.",
                                systemImage: "clock.arrow.circlepath"
                            )
                            Spacer()
                            Menu {
                                Picker("Filter", selection: $filter) {
                                    ForEach(HistoryFilter.allCases) { value in
                                        Text(value.title).tag(value)
                                    }
                                }
                            } label: {
                                Label(filter.title, systemImage: "line.3.horizontal.decrease.circle")
                            }
                            .menuStyle(.borderlessButton)
                            .tint(BranchSpacePalette.purple)
                        }
                    }

                    BranchSpaceReveal(delay: 0.08) {
                        HStack(spacing: 12) {
                            BranchSpaceMetricCard(
                                title: "Operations",
                                value: "\(model.receipts.count)",
                                detail: "Reviewed cleanup actions",
                                systemImage: "checklist",
                                tint: BranchSpacePalette.purple,
                                delay: 0.10
                            )
                            BranchSpaceMetricCard(
                                title: "Recovered estimate",
                                value: branchSpaceFormatBytes(recoveredBytes),
                                detail: "Based on recorded receipts",
                                systemImage: "internaldrive",
                                tint: BranchSpacePalette.teal,
                                delay: 0.15
                            )
                            BranchSpaceMetricCard(
                                title: "Needs attention",
                                value: "\(model.receipts.filter(\.needsAttention).count)",
                                detail: "Partial or failed operations",
                                systemImage: "exclamationmark.triangle",
                                tint: BranchSpacePalette.warning,
                                delay: 0.20
                            )
                        }
                    }

                    if visibleReceipts.isEmpty {
                        BranchSpaceGlassCard(tint: BranchSpacePalette.purple) {
                            BranchSpaceEmptyState(
                                title: filter == .all ? "No cleanup history" : "Nothing in this filter",
                                detail: filter == .all
                                    ? "BranchSpace will record every reviewed operation here."
                                    : "Try another filter or review a project in Worktrees.",
                                systemImage: "clock.arrow.circlepath",
                                actionTitle: filter == .all ? "Browse worktrees" : "Show all history",
                                action: filter == .all ? { model.selection = .worktrees } : { filter = .all }
                            )
                            .padding(.horizontal, 20)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            BranchSpaceSectionHeader(
                                title: "Receipts",
                                subtitle: "Select an entry to inspect paths, status, and restore information.",
                                systemImage: "list.bullet.rectangle"
                            )
                            ForEach(Array(visibleReceipts.enumerated()), id: \.element.id) { index, receipt in
                                BranchSpaceReveal(delay: min(0.28, Double(index) * 0.045)) {
                                    HistoryReceiptCard(
                                        receipt: receipt,
                                        isExpanded: Binding(
                                            get: { expandedIDs.contains(receipt.id) },
                                            set: { isExpanded in
                                                if isExpanded { expandedIDs.insert(receipt.id) }
                                                else { expandedIDs.remove(receipt.id) }
                                            }
                                        )
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 30)
                .padding(.top, 28)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Activity")
    }
}

private struct HistoryReceiptCard: View {
    @Environment(AppModel.self) private var model
    let receipt: CleanupReceipt
    @Binding var isExpanded: Bool
    @State private var copiedWakeCommand = false

    private var project: ProjectRecord? {
        model.projects.first { $0.id == receipt.projectID }
    }

    /// Put Back and Show in Trash appear only while the receipt has trashed results and hasn't been put back.
    private var canPutBack: Bool {
        receipt.status != .reverted && !PutBackOutcome.trashURLs(in: [receipt]).isEmpty
    }

    private var tint: Color {
        switch receipt.status {
        case .completed: return BranchSpacePalette.teal
        case .reverted: return BranchSpacePalette.blue
        default: return BranchSpacePalette.warning
        }
    }

    private var statusImage: String {
        switch receipt.status {
        case .completed: return "checkmark.circle.fill"
        case .reverted: return "arrow.uturn.backward.circle.fill"
        default: return "exclamationmark.triangle.fill"
        }
    }

    var body: some View {
        BranchSpaceGlassCard(tint: tint) {
            DisclosureGroup(isExpanded: $isExpanded) {
                VStack(alignment: .leading, spacing: 10) {
                    if receipt.paths.isEmpty {
                        Text("No paths were completed.")
                            .font(.caption)
                            .foregroundStyle(BranchSpacePalette.muted)
                    } else {
                        ForEach(receipt.paths, id: \.self) { path in
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle")
                                    .foregroundStyle(BranchSpacePalette.teal)
                                Text(branchSpaceCompactPath(URL(fileURLWithPath: path)))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(BranchSpacePalette.muted)
                                    .lineLimit(1)
                            }
                        }
                    }
                    if let command = receipt.wakeCommand {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Scripts are disabled by default. Review this command before running it.")
                                .font(.caption2)
                                .foregroundStyle(BranchSpacePalette.muted)
                            HStack(alignment: .top, spacing: 10) {
                                Text(command)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(BranchSpacePalette.ink)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Button {
                                    model.copyWakeCommand(for: receipt)
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                                        copiedWakeCommand = true
                                    }
                                } label: {
                                    Label(copiedWakeCommand ? "Copied" : "Copy", systemImage: copiedWakeCommand ? "checkmark" : "doc.on.doc")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                    if canPutBack {
                        HStack(spacing: 8) {
                            Button {
                                model.putBack([receipt])
                            } label: {
                                Label("Put Back", systemImage: "arrow.uturn.backward")
                            }
                            .disabled(model.isPuttingBack || model.isExecutingCleanup)
                            .help("Move these folders back where they were")
                            Button {
                                model.showInTrash([receipt])
                            } label: {
                                Label("Show in Trash", systemImage: "trash")
                            }
                            .help("Select these folders in the Trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .padding(.top, 2)
                    }
                    if let project {
                        Button {
                            model.openProject(project)
                        } label: {
                            Label("Open project folder", systemImage: "folder")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(BranchSpacePalette.blue)
                        .padding(.top, canPutBack ? 0 : 2)
                    }
                }
                .padding(.top, 10)
            } label: {
                HStack(spacing: 13) {
                    Image(systemName: statusImage)
                        .font(.title3)
                        .foregroundStyle(tint)
                        .frame(width: 38, height: 38)
                        .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(project?.repositoryName ?? "Project \(receipt.projectID.prefix(8))")
                            .font(.headline)
                            .foregroundStyle(BranchSpacePalette.ink)
                        HStack(spacing: 7) {
                            Text(project?.branchName ?? "Saved cleanup")
                            Text("·")
                            Text(receipt.createdAt.formatted(date: .abbreviated, time: .shortened))
                        }
                        .font(.caption)
                        .foregroundStyle(BranchSpacePalette.muted)
                    }
                    Spacer(minLength: 10)
                    VStack(alignment: .trailing, spacing: 6) {
                        BranchSpaceStatusPill(receipt.status.displayName, tint: tint)
                        Text(branchSpaceFormatBytes(receipt.estimatedBytes))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(BranchSpacePalette.muted)
                    }
                }
            }
            .padding(18)
        }
    }
}

private extension CleanupReceipt {
    /// Partial, failed, canceled or still-planned receipts. Completed and put-back ones need nothing.
    var needsAttention: Bool {
        status != .completed && status != .reverted
    }
}

private enum HistoryFilter: String, CaseIterable, Identifiable {
    case all
    case completed
    case attention

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All activity"
        case .completed: return "Completed"
        case .attention: return "Needs attention"
        }
    }
}
