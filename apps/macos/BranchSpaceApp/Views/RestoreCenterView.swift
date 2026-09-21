import SwiftUI
import BranchSpaceModels

struct RestoreCenterView: View {
    @Environment(AppModel.self) private var model

    private var recoveredBytes: UInt64 {
        model.receipts.reduce(0) { $0 + $1.estimatedBytes }
    }

    var body: some View {
        ZStack {
            RestoreBackdrop()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    BranchSpaceReveal {
                        HStack(alignment: .firstTextBaseline) {
                            BranchSpaceSectionHeader(
                                eyebrow: "Recovery",
                                title: "Restore Center",
                                subtitle: "Every cleanup keeps a clear path back to a working project.",
                                systemImage: "arrow.clockwise"
                            )
                            Spacer()
                            BranchSpaceStatusPill(
                                model.receipts.isEmpty ? "Ready when you are" : "\(model.receipts.count) saved",
                                tint: BranchSpacePalette.teal,
                                systemImage: "checkmark.shield"
                            )
                        }
                    }

                    BranchSpaceReveal(delay: 0.08) {
                        HStack(spacing: 12) {
                            BranchSpaceMetricCard(
                                title: "Hibernated",
                                value: "\(model.receipts.count)",
                                detail: "Cleanup receipts saved locally",
                                systemImage: "archivebox",
                                tint: BranchSpacePalette.purple,
                                delay: 0.10
                            )
                            BranchSpaceMetricCard(
                                title: "Space reviewed",
                                value: branchSpaceFormatBytes(recoveredBytes),
                                detail: "Trash-backed recovery estimate",
                                systemImage: "internaldrive",
                                tint: BranchSpacePalette.blue,
                                delay: 0.15
                            )
                        }
                    }

                    if model.receipts.isEmpty {
                        BranchSpaceGlassCard(tint: BranchSpacePalette.purple) {
                            BranchSpaceEmptyState(
                                title: "Nothing hibernated yet",
                                detail: "Review a generated-data cleanup from Worktrees and its wake instructions will appear here.",
                                systemImage: "arrow.clockwise",
                                actionTitle: "Browse worktrees",
                                action: { model.selection = .worktrees }
                            )
                            .padding(.horizontal, 20)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            BranchSpaceSectionHeader(
                                title: "Your recovery paths",
                                subtitle: "Wake commands are shown before anything runs.",
                                systemImage: "wand.and.stars"
                            )
                            ForEach(Array(model.receipts.enumerated()), id: \.element.id) { index, receipt in
                                BranchSpaceReveal(delay: min(0.28, Double(index) * 0.05)) {
                                    RestoreReceiptCard(receipt: receipt)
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

private struct RestoreReceiptCard: View {
    @Environment(AppModel.self) private var model
    let receipt: CleanupReceipt
    @State private var copied = false
    @State private var isExpanded = true

    private var project: ProjectRecord? {
        model.projects.first { $0.id == receipt.projectID }
    }

    var body: some View {
        BranchSpaceGlassCard(tint: receipt.status == .completed ? BranchSpacePalette.teal : .orange) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 13) {
                    Image(systemName: receipt.status == .completed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.title3)
                        .foregroundStyle(receipt.status == .completed ? BranchSpacePalette.teal : .orange)
                        .frame(width: 38, height: 38)
                        .background((receipt.status == .completed ? BranchSpacePalette.teal : .orange).opacity(0.11), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(project?.repositoryName ?? "Project \(receipt.projectID.prefix(8))")
                            .font(.headline)
                            .foregroundStyle(BranchSpacePalette.ink)
                        Text(project?.branchName ?? "Saved cleanup receipt")
                            .font(.subheadline)
                            .foregroundStyle(BranchSpacePalette.muted)
                        Text(receipt.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(BranchSpacePalette.muted)
                    }
                    Spacer(minLength: 12)
                    BranchSpaceStatusPill(receipt.status.rawValue.capitalized, tint: receipt.status == .completed ? BranchSpacePalette.teal : .orange)
                }

                HStack(spacing: 8) {
                    Label("\(receipt.paths.count) generated path\(receipt.paths.count == 1 ? "" : "s")", systemImage: "shippingbox")
                    Text("·")
                    Label(branchSpaceFormatBytes(receipt.estimatedBytes), systemImage: "internaldrive")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(BranchSpacePalette.muted)

                if let command = receipt.wakeCommand {
                    DisclosureGroup(isExpanded: $isExpanded) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Scripts are disabled by default. Review this command before running it.")
                                .font(.caption)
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
                                        copied = true
                                    }
                                } label: {
                                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            if let project {
                                Button {
                                    model.openProject(project)
                                } label: {
                                    Label("Open project folder", systemImage: "folder")
                                }
                                .buttonStyle(.borderless)
                                .foregroundStyle(BranchSpacePalette.blue)
                            }
                        }
                        .padding(.top, 10)
                    } label: {
                        Label("Wake instructions", systemImage: "terminal")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BranchSpacePalette.ink)
                    }
                }
            }
            .padding(19)
        }
    }
}

private struct RestoreBackdrop: View {
    var body: some View {
        ZStack {
            Color(red: 0.987, green: 0.989, blue: 0.997)
            Circle()
                .fill(BranchSpacePalette.teal.opacity(0.07))
                .frame(width: 460, height: 460)
                .blur(radius: 120)
                .offset(x: -330, y: -260)
            Circle()
                .fill(BranchSpacePalette.purple.opacity(0.07))
                .frame(width: 500, height: 500)
                .blur(radius: 125)
                .offset(x: 330, y: 300)
        }
        .allowsHitTesting(false)
    }
}
