import AppKit
import SwiftUI
import BranchSpaceModels
import SafetyEngine

/// The Worktrees inspector: one worktree in detail, a summary of a multiple selection, or a prompt to select.
struct WorktreeInspector: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let snapshot = model.presenter.snapshot
        let selection = model.worktreeSelection
        Group {
            if selection.count == 1, let id = selection.first, let project = snapshot.projectsByID[id], let row = snapshot.rowsByID[id] {
                ProjectInspector(project: project, row: row, usage: snapshot.usageByID[id])
                    .id(id)
            } else if selection.count > 1 {
                MultiSelectionInspector(rows: snapshot.rows.filter { selection.contains($0.id) })
            } else {
                ContentUnavailableView(
                    "No Selection",
                    systemImage: "sidebar.trailing",
                    description: Text("Select a worktree to see what BranchSpace found in it and why it's safe to clean.")
                )
            }
        }
        .accessibilityIdentifier("inspector")
    }
}

// MARK: - One worktree

private struct ProjectInspector: View {
    @Environment(AppModel.self) private var model
    let project: ProjectRecord
    let row: WorktreeRow
    let usage: ProjectUsage?

    private var eligibleItems: [GeneratedItem] { project.generatedItems.filter(\.isEligible) }
    private var excludedItems: [GeneratedItem] { project.generatedItems.filter { !$0.isEligible } }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: BSSpacing.s) {
                    Text(AgentWorktrees.branchLabel(for: project))
                        .font(.title3.weight(.semibold))
                        .bsRounded()
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Text("\(project.repositoryName) · \(project.isGitWorktree ? "Git worktree" : "Local project") · \(project.packageManager.rawValue)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(spacing: BSSpacing.xs + 2) {
                        StatusBadge(state: project.state)
                        ForEach(row.badges, id: \.title) { StatusBadge(safety: $0) }
                    }
                    .padding(.top, BSSpacing.xxs)
                    Text("Last source change \(branchSpaceActivity(project.lastSourceActivity))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, BSSpacing.xs)
            }

            Section("Storage") {
                StorageBar(segments: [
                    StorageSegment(id: "recoverable", label: "Recoverable", bytes: project.reclaimableBytes, color: BSColor.accent),
                    StorageSegment(id: "kept", label: "Kept", bytes: project.totalBytes > project.reclaimableBytes ? project.totalBytes - project.reclaimableBytes : 0, color: BSColor.kept)
                ], height: 8, showsLegend: false)
                .padding(.vertical, BSSpacing.xs)
                LabeledContent("Recoverable") { SizeLabel(bytes: project.reclaimableBytes, role: .reclaimable) }
                LabeledContent("On disk") { SizeLabel(bytes: project.storageEstimate.allocatedBytes) }
                LabeledContent("Logical size") { SizeLabel(bytes: project.storageEstimate.logicalBytes) }
                if !project.storageUncertainty.isEmpty {
                    Text(project.storageEstimate.recoveryDescription)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("What BranchSpace found") {
                if eligibleItems.isEmpty {
                    Label("Nothing rebuildable waits here.", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(eligibleItems) { item in
                        LabeledContent {
                            SizeLabel(bytes: item.bytes)
                        } label: {
                            Text(item.relativePath).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle)
                            Text(item.kind.displayName)
                        }
                        .contextMenu {
                            Button("Reveal in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([project.path.appendingPathComponent(item.relativePath)])
                            }
                        }
                    }
                }
                ForEach(excludedItems) { item in
                    Label {
                        Text("\(item.relativePath) — not included: \(item.exclusion?.message ?? "")")
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "minus.circle")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }

            Section("Safety") {
                EvidenceRow(evidence: .git(isGitWorktree: project.isGitWorktree, state: project.gitState))
                EvidenceRow(evidence: .processes(usage))
                if let command = row.wakeCommand {
                    VStack(alignment: .leading, spacing: BSSpacing.s) {
                        EvidenceRow(evidence: SafetyEvidence(kind: .good, text: "Dependencies restore from the lockfile"))
                        CommandField(command: command)
                        WakeButton(project: project)
                    }
                } else {
                    EvidenceRow(evidence: SafetyEvidence(kind: .unknown, text: "No lockfile — dependencies can't be restored automatically"))
                }
            }

            Section("Location") {
                Text(row.compactPath)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Reveal in Finder") { model.openProject(project) }
                    Button("Open in Terminal") { model.openTerminal(project) }
                }
            }
        }
        .formStyle(.grouped)
        .bsBottomBar {
            ReviewBar(projects: [project], bytes: project.reclaimableBytes)
        }
    }
}

// MARK: - Several worktrees

private struct MultiSelectionInspector: View {
    @Environment(AppModel.self) private var model
    let rows: [WorktreeRow]

    private var bytes: UInt64 { rows.reduce(0) { $0 + $1.reclaimableBytes } }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: BSSpacing.xs) {
                    Text("\(rows.count) worktrees selected")
                        .font(.title3.weight(.semibold))
                        .bsRounded()
                    HStack(spacing: BSSpacing.xs) {
                        SizeLabel(bytes: bytes, role: .reclaimable)
                        Text("recoverable in total").foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
                .padding(.vertical, BSSpacing.xs)
            }
            Section("Selection") {
                ForEach(rows) { row in
                    LabeledContent {
                        SizeLabel(bytes: row.reclaimableBytes, role: .reclaimable)
                    } label: {
                        Text(row.branchName).lineLimit(1).truncationMode(.middle)
                        Text(row.repositoryName)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .bsBottomBar {
            ReviewBar(projects: model.selectedWorktrees, bytes: bytes)
        }
    }
}

// MARK: - Shared

/// The inspector's one primary action, pinned under the form.
private struct ReviewBar: View {
    @Environment(AppModel.self) private var model
    let projects: [ProjectRecord]
    let bytes: UInt64

    var body: some View {
        VStack(spacing: BSSpacing.xs + 2) {
            Button {
                model.buildPlans(for: projects)
            } label: {
                Text(projects.count > 1 ? "Review Cleanup for \(projects.count) Worktrees…" : "Review Cleanup…")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(bytes == 0 || model.isBuildingCleanupReview || model.isExecutingCleanup)
            Text(bytes == 0 ? "Nothing to clean here." : "You'll see exactly what moves to the Trash before anything changes.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(BSSpacing.l)
    }
}

/// A shell command, monospaced and selectable, with a Copy button that confirms itself.
struct CommandField: View {
    let command: String
    var onCopy: (() -> Void)?
    @State private var copied = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: BSSpacing.s) {
            Text(command)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                if let onCopy {
                    onCopy()
                } else {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                }
                withBSAnimation(BSMotion.snappy, reduceMotion: reduceMotion) { copied = true }
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.5))
                    withBSAnimation(BSMotion.snappy, reduceMotion: reduceMotion) { copied = false }
                }
            } label: {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .contentTransition(.symbolEffect(.replace))
            }
            .controlSize(.small)
            .help("Copy this command")
        }
        .padding(BSSpacing.s)
        .quietSurface(cornerRadius: BSRadius.control)
    }
}
