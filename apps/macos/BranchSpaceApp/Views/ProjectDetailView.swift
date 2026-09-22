import SwiftUI
import BranchSpaceModels
import SafetyEngine

struct ProjectDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            if let project = model.selectedProject {
                VStack(alignment: .leading, spacing: 20) {
                    if model.isScanning {
                        ScanningDetailBanner()
                    }

                    BranchSpaceReveal {
                        ProjectHero(project: project)
                    }

                    BranchSpaceReveal(delay: 0.07) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 360), spacing: 12)], spacing: 12) {
                            BranchSpaceMetricCard(
                                title: "Logical size",
                                value: branchSpaceFormatBytes(project.storageEstimate.logicalBytes),
                                detail: "Files as the project sees them",
                                systemImage: "doc.text",
                                tint: BranchSpacePalette.blue,
                                delay: 0.08
                            )
                            BranchSpaceMetricCard(
                                title: "Allocated",
                                value: branchSpaceFormatBytes(project.storageEstimate.allocatedBytes),
                                detail: "Space currently used on disk",
                                systemImage: "internaldrive",
                                tint: BranchSpacePalette.teal,
                                delay: 0.13
                            )
                            BranchSpaceMetricCard(
                                title: "Rebuildable",
                                value: branchSpaceFormatBytes(project.reclaimableBytes),
                                detail: project.reclaimableBytes > 0 ? "Safe candidates to review" : "No generated data found",
                                systemImage: "sparkles",
                                tint: BranchSpacePalette.purple,
                                delay: 0.18
                            )
                            BranchSpaceMetricCard(
                                title: "Package manager",
                                value: project.packageManager.rawValue,
                                detail: "Lockfile-compatible restore",
                                systemImage: "shippingbox",
                                tint: BranchSpacePalette.warning,
                                delay: 0.23
                            )
                        }
                    }

                    if !project.storageUncertainty.isEmpty {
                        BranchSpaceReveal(delay: 0.12) {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "info.circle.fill")
                                    .foregroundStyle(BranchSpacePalette.warning)
                                Text(project.storageEstimate.recoveryDescription)
                                    .font(.subheadline)
                                    .foregroundStyle(BranchSpacePalette.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(15)
                            .background(BranchSpacePalette.warning.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }

                    BranchSpaceReveal(delay: 0.16) {
                        GeneratedDataCard(project: project)
                    }

                    BranchSpaceReveal(delay: 0.21) {
                        SafetyCard(project: project, usage: model.projectUsage[project.id])
                    }

                    BranchSpaceReveal(delay: 0.26) {
                        ProjectActionBar(project: project)
                    }
                }
                .padding(28)
            } else if model.isScanning {
                BranchSpaceLoadingState(
                    title: "Preparing project detail",
                    detail: model.statusMessage,
                    progress: nil,
                    systemImage: "arrow.triangle.branch"
                )
                .frame(maxWidth: .infinity, minHeight: 500)
            } else {
                BranchSpaceEmptyState(
                    title: "Select a project",
                    detail: "Choose a worktree to understand its storage and safety state.",
                    systemImage: "arrow.triangle.branch"
                )
                .frame(maxWidth: .infinity, minHeight: 500)
            }
        }
        .scrollIndicators(.hidden)
        .background(BranchSpaceCanvas())
    }
}

private struct ProjectHero: View {
    let project: ProjectRecord

    var body: some View {
        BranchSpaceGlassCard(tint: project.state == .dormant ? BranchSpacePalette.purple : BranchSpacePalette.blue) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    BranchSpaceMark(size: 48)
                    identity
                    Spacer(minLength: 12)
                    metadata(alignment: .trailing)
                }

                VStack(alignment: .leading, spacing: 15) {
                    HStack(alignment: .top, spacing: 14) {
                        BranchSpaceMark(size: 44)
                        identity
                    }
                    Divider().opacity(0.34)
                    metadata(alignment: .leading)
                }
            }
            .padding(21)
        }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    repositoryName
                    StateBadge(state: project.state)
                }
                VStack(alignment: .leading, spacing: 8) {
                    repositoryName
                    StateBadge(state: project.state)
                }
            }
            HStack(spacing: 7) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.caption.weight(.semibold))
                Text(project.branchName)
                    .font(.title3.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(BranchSpacePalette.ink.opacity(0.78))
            Text(branchSpaceCompactPath(project.path))
                .font(.caption.monospaced())
                .foregroundStyle(BranchSpacePalette.muted)
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var repositoryName: some View {
        Text(project.repositoryName)
            .font(.system(size: 27, weight: .bold, design: .rounded))
            .foregroundStyle(BranchSpacePalette.ink)
            .lineLimit(1)
            .truncationMode(.middle)
    }

    private func metadata(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 7) {
            Text(project.isGitWorktree ? "Git worktree" : "Local project")
                .font(.caption.weight(.semibold))
                .foregroundStyle(BranchSpacePalette.muted)
            HStack(spacing: 6) {
                Circle()
                    .fill(BranchSpacePalette.teal)
                    .frame(width: 7, height: 7)
                Text(branchSpaceActivity(project.lastSourceActivity))
                    .font(.caption)
                    .foregroundStyle(BranchSpacePalette.muted)
            }
        }
    }
}

private struct ScanningDetailBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
                .tint(BranchSpacePalette.purple)
            Text("Refreshing storage intelligence")
                .font(.caption.weight(.semibold))
                .foregroundStyle(BranchSpacePalette.purple)
            Spacer()
            Text(model.scanProgress?.currentLocation?.lastPathComponent ?? "Scanning locally…")
                .font(.caption)
                .foregroundStyle(BranchSpacePalette.muted)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(BranchSpacePalette.purple.opacity(0.08), in: Capsule())
    }
}

private struct GeneratedDataCard: View {
    let project: ProjectRecord

    private var eligibleItems: [GeneratedItem] {
        project.generatedItems.filter(\.isEligible)
    }

    private var excludedItems: [GeneratedItem] {
        project.generatedItems.filter { !$0.isEligible }
    }

    var body: some View {
        BranchSpaceGlassCard(tint: BranchSpacePalette.purple) {
            VStack(alignment: .leading, spacing: 13) {
                BranchSpaceSectionHeader(
                    title: "What BranchSpace found",
                    subtitle: eligibleItems.isEmpty ? "No known generated directories were found." : "These paths can be rebuilt without touching source code.",
                    systemImage: "sparkles"
                )

                if eligibleItems.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle")
                            .foregroundStyle(BranchSpacePalette.teal)
                        Text("Nothing is waiting for cleanup here.")
                            .font(.subheadline)
                            .foregroundStyle(BranchSpacePalette.muted)
                    }
                    .padding(.top, 4)

                    if !excludedItems.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(excludedItems) { item in
                                ExcludedItemRow(item: item)
                            }
                        }
                        .padding(.top, 4)
                    }
                } else {
                    VStack(spacing: 8) {
                        ForEach(eligibleItems) { item in
                            BranchSpaceHoverAction(action: { NSWorkspace.shared.open(project.path.appendingPathComponent(item.relativePath)) }) {
                                HStack(spacing: 11) {
                                    Image(systemName: "shippingbox.fill")
                                        .foregroundStyle(BranchSpacePalette.purple)
                                        .frame(width: 28, height: 28)
                                        .background(BranchSpacePalette.purple.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.relativePath)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(BranchSpacePalette.ink)
                                        Text("\(branchSpaceFormatBytes(item.bytes)) · \(item.kind.displayName)")
                                            .font(.caption)
                                            .foregroundStyle(BranchSpacePalette.muted)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(BranchSpacePalette.muted)
                                }
                                .padding(10)
                                .background(BranchSpacePalette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}

private struct SafetyCard: View {
    let project: ProjectRecord
    let usage: ProjectUsage?

    private var excludedItems: [GeneratedItem] {
        project.generatedItems.filter { !$0.isEligible }
    }

    private var gitEvidence: SafetyEvidence {
        .git(isGitWorktree: project.isGitWorktree, state: project.gitState)
    }

    private var processEvidence: SafetyEvidence {
        .processes(usage)
    }

    /// The Restore evidence line: available wake command in monospace, or the "no lockfile" fallback.
    private var restoreLine: (kind: SafetyEvidence.Kind, text: Text) {
        if let plan = try? WakeCommandBuilder().make(for: project.packageManager, workingDirectory: project.path) {
            let text = Text("Restore dependencies later with ")
                .font(.subheadline)
                .foregroundStyle(BranchSpacePalette.ink)
            + Text(plan.displayCommand)
                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                .foregroundStyle(BranchSpacePalette.ink)
            return (.good, text)
        }
        return (.unknown, Text("No lockfile — dependencies can't be restored automatically")
            .font(.subheadline)
            .foregroundStyle(BranchSpacePalette.ink))
    }

    var body: some View {
        BranchSpaceGlassCard(tint: BranchSpacePalette.teal) {
            VStack(alignment: .leading, spacing: 13) {
                BranchSpaceSectionHeader(
                    title: "Safety",
                    subtitle: "What BranchSpace verified before allowing a cleanup here.",
                    systemImage: "checkmark.shield"
                )
                VStack(alignment: .leading, spacing: 10) {
                    SafetyEvidenceRow(
                        kind: gitEvidence.kind,
                        text: Text(gitEvidence.text).font(.subheadline).foregroundStyle(BranchSpacePalette.ink)
                    )
                    SafetyEvidenceRow(
                        kind: processEvidence.kind,
                        text: Text(processEvidence.text).font(.subheadline).foregroundStyle(BranchSpacePalette.ink)
                    )
                    SafetyEvidenceRow(kind: restoreLine.kind, text: restoreLine.text)
                    ForEach(excludedItems) { item in
                        ExcludedItemRow(item: item)
                    }
                }
            }
            .padding(20)
        }
    }
}

private struct SafetyEvidenceRow: View {
    let kind: SafetyEvidence.Kind
    /// Already styled by the caller, so a mixed-font line (the monospaced Restore command) keeps its per-run
    /// styling instead of being flattened by a modifier applied here.
    let text: Text

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: kind.systemImage)
                .foregroundStyle(kind.tint)
                .font(.subheadline)
            text
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// "<name> — not included: <exclusion message>", shared by the Safety section's excluded-folder rows and,
/// when nothing is eligible, "What BranchSpace found"'s explanation of why.
private struct ExcludedItemRow: View {
    let item: GeneratedItem

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "minus.circle")
                .foregroundStyle(BranchSpacePalette.muted)
                .font(.subheadline)
            Text("\(item.relativePath) — not included: \(item.exclusion?.message ?? "")")
                .font(.subheadline)
                .foregroundStyle(BranchSpacePalette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ProjectActionBar: View {
    @Environment(AppModel.self) private var model
    let project: ProjectRecord

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                reviewButton
                openFolderButton
                openTerminalButton
                Spacer()
            }

            VStack(alignment: .leading, spacing: 9) {
                reviewButton
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 9) {
                    openFolderButton
                    openTerminalButton
                }
            }
        }
        .padding(.top, 2)
    }

    private var reviewButton: some View {
        Button {
            model.buildPlan(for: project)
        } label: {
            Label("Review cleanup", systemImage: "sparkles")
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(BranchSpacePalette.purple)
    }

    private var openFolderButton: some View {
        Button {
            model.openProject(project)
        } label: {
            Label("Open folder", systemImage: "folder")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    private var openTerminalButton: some View {
        Button {
            model.openTerminal(project)
        } label: {
            Label("Open terminal", systemImage: "terminal")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}

private struct StateBadge: View {
    let state: ProjectState

    var body: some View {
        BranchSpaceStatusPill(
            state.displayName,
            tint: state.badge.tint,
            systemImage: state.badge.systemImage
        )
    }
}
