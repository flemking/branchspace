import AppKit
import SwiftUI
import BranchSpaceModels

/// The first thing BranchSpace shows: how much space the chosen folder's worktrees could give back, where it is,
/// and the one action that recovers most of it.
struct OverviewView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let snapshot = model.presenter.snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: BSSpacing.xxl) {
                if snapshot.isEmpty && !model.isScanning {
                    BSEmptyState(
                        title: "No projects found",
                        systemImage: "folder.badge.questionmark",
                        detail: "BranchSpace didn't find Git repositories or JavaScript projects here. Add the folders where your projects live.",
                        actionTitle: "Add Folder…",
                        action: { model.chooseAdditionalLocations() }
                    )
                    .frame(maxWidth: .infinity, minHeight: 420)
                } else {
                    StorageHero(snapshot: snapshot, isScanning: model.isScanning)
                    MetricStrip {
                        MetricTile(
                            label: "Measured",
                            value: branchSpaceFormatBytes(snapshot.totals.totalBytes),
                            numericValue: Double(snapshot.totals.totalBytes),
                            footnote: "across \(snapshot.totals.projectCount) projects"
                        )
                        MetricTile(
                            label: "Repositories",
                            value: "\(snapshot.totals.repositoryCount)",
                            numericValue: Double(snapshot.totals.repositoryCount),
                            footnote: snapshot.groups.contains(where: \.isLocal) ? "plus local projects" : "with their worktrees"
                        )
                        MetricTile(
                            label: "Dormant",
                            value: "\(snapshot.totals.stateCounts[.dormant, default: 0])",
                            numericValue: Double(snapshot.totals.stateCounts[.dormant, default: 0]),
                            // Not every dormant checkout holds rebuildable data; say how many do, so this matches the headline.
                            footnote: snapshot.totals.dormantReclaimableBytes > 0
                                ? "\(snapshot.totals.dormantReclaimableCount) hold \(branchSpaceFormatBytes(snapshot.totals.dormantReclaimableBytes))"
                                : "nothing waiting"
                        )
                    }
                    .bsAnimation(BSMotion.hero, value: snapshot.totals)

                    if !snapshot.issues.isEmpty {
                        ScanIssuesCallout(issues: snapshot.issues)
                    }

                    LargestReclaimableList(snapshot: snapshot, isScanning: model.isScanning)
                }
            }
            .padding(BSSpacing.xl)
            .padding(.bottom, BSSpacing.xxxl)
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }
}

// MARK: - Hero

/// The storage ring and the headline beside it, with the state bar underneath.
private struct StorageHero: View {
    @Environment(AppModel.self) private var model
    let snapshot: WorkspaceSnapshot
    let isScanning: Bool

    private var totals: WorkspaceTotals { snapshot.totals }

    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.xl) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: BSSpacing.xxl) {
                    donut.frame(width: 188, height: 188)
                    // An ideal width, so the long summary wraps here instead of pushing to the stacked layout.
                    headline.frame(idealWidth: 380, maxWidth: 520, alignment: .leading)
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: BSSpacing.xl) {
                    donut.frame(width: 160, height: 160)
                    headline
                }
            }

            StorageBar(segments: stateSegments, height: 12) { segment in
                guard let filter = WorktreeFilter(rawValue: segment.id) else { return }
                model.worktreeFilter = filter
                model.selection = .worktrees
            }
        }
        .bsGlassPanel()
        .bsTilt(maxAngle: 2)
        .bsAnimation(BSMotion.hero, value: totals)
    }

    private var donut: some View {
        StorageDonut(slices: slices, isIndeterminate: isScanning && snapshot.isEmpty) {
            VStack(spacing: BSSpacing.xxs) {
                Text(recoverableShare, format: .percent.precision(.fractionLength(0)))
                    .font(.title.weight(.semibold))
                    .bsRounded()
                    .monospacedDigit()
                    .contentTransition(.numericText(value: recoverableShare))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("of measured")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var recoverableShare: Double {
        totals.totalBytes == 0 ? 0 : Double(totals.reclaimableBytes) / Double(totals.totalBytes)
    }

    private var slices: [DonutSlice] {
        [
            DonutSlice(id: "dormant", label: "Recoverable from dormant worktrees", bytes: totals.dormantReclaimableBytes, color: BSColor.accent),
            DonutSlice(id: "other", label: "Recoverable elsewhere", bytes: totals.otherReclaimableBytes, color: BSColor.accent.opacity(0.45)),
            DonutSlice(id: "kept", label: "Source and kept data", bytes: totals.keptBytes, color: BSColor.kept)
        ]
    }

    /// Reclaimable bytes by state, for the bar. Only states that can be filtered deep-link.
    private var stateSegments: [StorageSegment] {
        [ProjectState.dormant, .recent, .active, .locked, .protected, .hibernated].map { state in
            StorageSegment(
                id: state.rawValue,
                label: state.displayName,
                bytes: totals.reclaimableByState[state, default: 0],
                color: state.badge.tint,
                // Only states Worktrees can filter by deep-link.
                isSelectable: WorktreeFilter(rawValue: state.rawValue) != nil
            )
        }
    }

    @ViewBuilder
    private var headline: some View {
        VStack(alignment: .leading, spacing: BSSpacing.m) {
            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                if totals.reclaimableBytes > 0 || isScanning {
                    SizeLabel(bytes: totals.reclaimableBytes)
                        .bsHeroNumeral()
                        .foregroundStyle(BSColor.accent)
                    Text(isScanning ? "recoverable so far" : "can be recovered")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Nothing to recover")
                        .font(.largeTitle.weight(.semibold))
                        .bsRounded()
                    Text("Every worktree here is already lean.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }

            Text(summary)
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: BSSpacing.s) {
                CleanUpButton(snapshot: snapshot, isScanning: isScanning)
                Button(totals.dormantReclaimableCount > 0 ? "Choose Worktrees…" : "Show All Worktrees") {
                    if totals.dormantReclaimableCount > 0 {
                        chooseDormant()
                    } else {
                        model.worktreeFilter = .all
                        model.selection = .worktrees
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .help("Pick which worktrees to clean in Worktrees")
            }
            .padding(.top, BSSpacing.xs)
            if model.isFreeOneClickAvailable && totals.reclaimableBytes > 0 && !isScanning {
                Label("Your first one-click Clean Up is free. Choosing worktrees is always free.", systemImage: "gift")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var summary: String {
        let measured = "\(branchSpaceFormatBytes(totals.totalBytes)) measured across \(totals.projectCount) project\(totals.projectCount == 1 ? "" : "s")"
        guard totals.dormantReclaimableCount > 0 else { return measured }
        let dormant = "\(branchSpaceFormatBytes(totals.dormantReclaimableBytes)) of it in \(totals.dormantReclaimableCount) dormant worktree\(totals.dormantReclaimableCount == 1 ? "" : "s")"
        return "\(dormant) · \(measured)"
    }

    /// Opens Worktrees on the dormant filter with the dormant worktrees that hold something already selected, for
    /// people who want to pick and choose before a review.
    private func chooseDormant() {
        model.worktreeFilter = .dormant
        model.worktreeSelection = Set(snapshot.rows.filter { $0.state == .dormant && $0.reclaimableBytes > 0 }.map(\.id))
        model.isInspectorPresented = true
        model.selection = .worktrees
    }
}

// MARK: - Clean up

/// The one-button path to reclaiming space: every rebuildable folder in dormant worktrees, straight into the review
/// sheet. The review is the confirmation — nothing moves until "Move to Trash" there. A menu arrow adds recent
/// worktrees for a bigger clean.
private struct CleanUpButton: View {
    @Environment(AppModel.self) private var model
    let snapshot: WorkspaceSnapshot
    let isScanning: Bool

    private var dormant: [WorktreeRow] { snapshot.rows.filter { $0.state == .dormant && $0.reclaimableBytes > 0 } }
    private var recent: [WorktreeRow] { snapshot.rows.filter { $0.state == .recent && $0.reclaimableBytes > 0 } }

    var body: some View {
        let dormant = dormant
        let recent = recent
        let isLocked = !model.license.canUseOneClickCleanUp
        GlassEffectContainer(spacing: BSSpacing.xs) {
            HStack(spacing: BSSpacing.xs) {
                if model.isBuildingCleanupReview {
                    Button {} label: {
                        HStack(spacing: BSSpacing.s) {
                            ProgressView().controlSize(.small)
                            Text("Preparing Review…")
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(true)
                } else if !(dormant.isEmpty && recent.isEmpty) {
                    Button {
                        model.cleanUp(includingRecent: dormant.isEmpty)
                    } label: {
                        HStack(spacing: BSSpacing.s) {
                            Text(dormant.isEmpty ? "Clean Up \(bytes(recent)) from Recent Worktrees" : "Clean Up \(bytes(dormant))")
                            if isLocked { Image(systemName: "lock.fill").font(.caption) }
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .help(isScanning
                        ? "Available when the scan finishes"
                        : isLocked
                            ? "One-click Clean Up is part of BranchSpace Pro. Choosing worktrees yourself stays free."
                            : "Review exactly what moves to the Trash, then confirm. Nothing changes until you do.")
                    .accessibilityIdentifier("overview-clean-up")

                    if !dormant.isEmpty && !recent.isEmpty {
                        Menu {
                            Button("Include Recent Worktrees — \(bytes(dormant + recent))") { model.cleanUp(includingRecent: true) }
                            Text("\(recent.count) recent worktree\(recent.count == 1 ? "" : "s") add \(bytes(recent)). You may be using them this week.")
                        } label: {
                            Label("More Clean-Up Options", systemImage: "chevron.down")
                                .labelStyle(.iconOnly)
                        }
                        .menuStyle(.button)
                        .menuIndicator(.hidden)
                        .buttonStyle(.glass)
                        .fixedSize()
                        .help("Include recent worktrees for a bigger clean")
                    }
                }
            }
        }
        .controlSize(.large)
        .disabled(isScanning || model.isExecutingCleanup)
    }

    private func bytes(_ rows: [WorktreeRow]) -> String {
        branchSpaceFormatBytes(rows.reduce(0) { $0 + $1.reclaimableBytes })
    }
}

// MARK: - Issues

/// Paths the scan couldn't read, disclosed on demand.
private struct ScanIssuesCallout: View {
    let issues: [ScanIssue]
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: BSSpacing.s) {
                ForEach(issues.prefix(6)) { issue in
                    VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                        Text(branchSpaceCompactPath(issue.path)).bsPath()
                        Text(issue.message)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if issues.count > 6 {
                    Text("and \(issues.count - 6) more")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, BSSpacing.s)
            .textSelection(.enabled)
        } label: {
            Label {
                Text(issues.count == 1 ? "1 path couldn't be read and was skipped" : "\(issues.count) paths couldn't be read and were skipped")
                    .font(.callout.weight(.medium))
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(BSColor.warning)
            }
        }
        .padding(BSSpacing.l)
        .quietSurface()
    }
}

// MARK: - Largest recoverable

/// The worktrees holding the most rebuildable data. A click opens it in Worktrees with the inspector.
private struct LargestReclaimableList: View {
    @Environment(AppModel.self) private var model
    let snapshot: WorkspaceSnapshot
    let isScanning: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.m) {
            SectionHeader(title: "Most to recover") {
                if !snapshot.largestReclaimable.isEmpty {
                    Button("Show All") {
                        model.worktreeFilter = .all
                        model.selection = .worktrees
                    }
                    .buttonStyle(.link)
                }
            }

            if snapshot.largestReclaimable.isEmpty {
                if isScanning {
                    PlaceholderRows(count: 4)
                } else {
                    Text("No worktree holds rebuildable data right now.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(snapshot.largestReclaimable.enumerated()), id: \.element.id) { index, row in
                        if index > 0 { Divider() }
                        ReclaimableRow(row: row) { open(row) }
                    }
                }
                .bsAnimation(BSMotion.stream, value: snapshot.largestReclaimable.map(\.id))
            }
        }
    }

    private func open(_ row: WorktreeRow) {
        model.worktreeFilter = .all
        model.worktreeSelection = [row.id]
        model.isInspectorPresented = true
        model.selection = .worktrees
    }
}

private struct ReclaimableRow: View {
    let row: WorktreeRow
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: BSSpacing.l) {
                VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                    Text(row.branchName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(row.repositoryName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                StatusBadge(state: row.state, style: .inline)
                    .frame(width: 104, alignment: .leading)
                Text(branchSpaceActivity(row.lastActivity))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: 112, alignment: .leading)
                SizeLabel(bytes: row.reclaimableBytes, role: .reclaimable)
                    .font(.callout.weight(.medium))
                    .frame(width: 80, alignment: .trailing)
            }
            .padding(.horizontal, BSSpacing.s)
            .padding(.vertical, BSSpacing.s)
            .contentShape(Rectangle())
            .background {
                if isHovering {
                    RoundedRectangle(cornerRadius: BSRadius.control, style: .continuous).fill(.fill.quaternary)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(row.compactPath)
        .accessibilityLabel("\(row.repositoryName), \(row.branchName), \(row.state.displayName), \(branchSpaceFormatBytes(row.reclaimableBytes)) recoverable")
        .accessibilityHint("Opens it in Worktrees")
    }
}
