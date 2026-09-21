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
            case .attention: return receipt.status != .completed
            }
        }
    }

    private var recoveredBytes: UInt64 {
        model.receipts.reduce(0) { $0 + $1.estimatedBytes }
    }

    var body: some View {
        ZStack {
            HistoryBackdrop()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    BranchSpaceReveal {
                        HStack(alignment: .firstTextBaseline) {
                            BranchSpaceSectionHeader(
                                eyebrow: "Local record",
                                title: "History",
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
                                value: "\(model.receipts.filter { $0.status != .completed }.count)",
                                detail: "Partial or failed operations",
                                systemImage: "exclamationmark.triangle",
                                tint: .orange,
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
                                title: "Activity",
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
        .navigationTitle("")
    }
}

private struct HistoryReceiptCard: View {
    @Environment(AppModel.self) private var model
    let receipt: CleanupReceipt
    @Binding var isExpanded: Bool

    private var project: ProjectRecord? {
        model.projects.first { $0.id == receipt.projectID }
    }

    var body: some View {
        BranchSpaceGlassCard(tint: receipt.status == .completed ? BranchSpacePalette.teal : .orange) {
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
                        Text("Wake: \(command)")
                            .font(.caption.monospaced())
                            .foregroundStyle(BranchSpacePalette.ink.opacity(0.75))
                            .textSelection(.enabled)
                    }
                }
                .padding(.top, 10)
            } label: {
                HStack(spacing: 13) {
                    Image(systemName: receipt.status == .completed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.title3)
                        .foregroundStyle(receipt.status == .completed ? BranchSpacePalette.teal : .orange)
                        .frame(width: 38, height: 38)
                        .background((receipt.status == .completed ? BranchSpacePalette.teal : .orange).opacity(0.11), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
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
                        BranchSpaceStatusPill(receipt.status.rawValue.capitalized, tint: receipt.status == .completed ? BranchSpacePalette.teal : .orange)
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

private struct HistoryBackdrop: View {
    var body: some View {
        ZStack {
            Color(red: 0.987, green: 0.989, blue: 0.997)
            Circle()
                .fill(BranchSpacePalette.purple.opacity(0.06))
                .frame(width: 520, height: 520)
                .blur(radius: 125)
                .offset(x: 350, y: -280)
            Circle()
                .fill(BranchSpacePalette.blue.opacity(0.05))
                .frame(width: 440, height: 440)
                .blur(radius: 110)
                .offset(x: -300, y: 320)
        }
        .allowsHitTesting(false)
    }
}
