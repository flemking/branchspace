import SwiftUI
import BranchSpaceModels

/// The last step before anything changes: the review answers what will change, why it's safe, what stays untouched
/// and how to restore it, then moves the approved folders to the Trash. After a run that needs attention, the same
/// sheet shows the results.
struct ReviewCleanupView: View {
    @Environment(AppModel.self) private var model
    let review: CleanupReview
    let results: CleanupResults?
    @State private var isApplying = false

    private var isExecuting: Bool { isApplying || model.isExecutingCleanup }

    var body: some View {
        Group {
            if let results {
                CleanupResultsView(sheetID: review.id, results: results)
            } else {
                ReviewForm(
                    review: review,
                    summary: CleanupTrustSummary(review: review, usage: model.projectUsage),
                    isExecuting: isExecuting,
                    onExecute: execute
                )
            }
        }
        .frame(minWidth: 620, idealWidth: 680, minHeight: 560, idealHeight: 720)
        .interactiveDismissDisabled(isExecuting)
    }

    private func execute() {
        isApplying = true
        Task { @MainActor in
            await Task.yield()
            await model.executeCurrentReview()
            isApplying = false
        }
    }
}

private struct ReviewForm: View {
    @Environment(AppModel.self) private var model
    let review: CleanupReview
    let summary: CleanupTrustSummary
    let isExecuting: Bool
    let onExecute: () -> Void

    var body: some View {
        Form {
            Section {
                ReviewHeader(summary: summary)
            }

            if summary.isEmpty {
                Section {
                    ContentUnavailableView(
                        "Nothing safe to clean",
                        systemImage: "checkmark.shield",
                        description: Text("BranchSpace didn't find approved generated folders here, so nothing will change.")
                    )
                }
            } else {
                TrustSection(question: .whatChanges) {
                    ForEach(summary.whatChanges) { group in
                        ChangeGroupRows(group: group, showsTitle: summary.whatChanges.count > 1, startsExpanded: summary.whatChanges.count <= 3)
                    }
                }
            }

            TrustSection(question: .whySafe) {
                ForEach(Array(summary.whySafe.enumerated()), id: \.offset) { _, evidence in
                    EvidenceRow(evidence: evidence)
                }
                if let expiresAt = summary.expiresAt {
                    Label {
                        Text("This review stays valid until \(expiresAt.formatted(date: .omitted, time: .shortened)), then it's prepared again")
                    } icon: {
                        Image(systemName: "clock").foregroundStyle(.secondary)
                    }
                }
            }

            TrustSection(question: .untouched) {
                ForEach(summary.untouched, id: \.self) { line in
                    Label {
                        Text(line)
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(BSColor.active)
                    }
                }
                if !summary.protectedPaths.isEmpty {
                    DisclosureGroup("Protected paths the plan left out (\(summary.protectedPaths.count))") {
                        ForEach(summary.protectedPaths) { path in
                            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                                Text(summary.projectCount > 1 ? "\(path.projectTitle) · \(path.name)" : path.name)
                                    .font(.callout.monospaced())
                                Text(path.reason)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            TrustSection(question: .restore) {
                ForEach(summary.restore) { step in
                    VStack(alignment: .leading, spacing: BSSpacing.xs) {
                        Text(step.title).fontWeight(.medium)
                        Text(step.detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let command = step.command {
                            CommandField(command: command)
                                .padding(.top, BSSpacing.xxs)
                        }
                    }
                    .padding(.vertical, BSSpacing.xxs)
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaBar(edge: .bottom) {
            ReviewFooter(review: review, summary: summary, isExecuting: isExecuting, onExecute: onExecute)
        }
    }
}

private struct ReviewHeader: View {
    let summary: CleanupTrustSummary

    var body: some View {
        HStack(alignment: .center, spacing: BSSpacing.l) {
            Image(systemName: "trash")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(BSColor.accent)
                .frame(width: 52, height: 52)
                .background(BSColor.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: BSRadius.surface, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                SizeLabel(bytes: summary.bytes)
                    .font(.system(size: 30, weight: .semibold))
                    .monospacedDigit()
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, BSSpacing.s)
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        guard !summary.isEmpty else { return "Nothing will move" }
        let folders = "\(summary.candidateCount) folder\(summary.candidateCount == 1 ? "" : "s")"
        let worktrees = "\(summary.projectCount) worktree\(summary.projectCount == 1 ? "" : "s")"
        return "will move to the Trash: \(folders) from \(worktrees)"
    }
}

private struct ChangeGroupRows: View {
    let group: CleanupTrustSummary.ChangeGroup
    let showsTitle: Bool
    @State private var isExpanded: Bool

    init(group: CleanupTrustSummary.ChangeGroup, showsTitle: Bool, startsExpanded: Bool) {
        self.group = group
        self.showsTitle = showsTitle
        _isExpanded = State(initialValue: startsExpanded)
    }

    var body: some View {
        if showsTitle {
            DisclosureGroup(isExpanded: $isExpanded) {
                items
            } label: {
                LabeledContent {
                    SizeLabel(bytes: group.bytes)
                } label: {
                    Text(group.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                }
            }
        } else {
            items
        }
    }

    private var items: some View {
        ForEach(group.items) { item in
            LabeledContent {
                SizeLabel(bytes: item.bytes)
            } label: {
                Text(item.name).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle)
                Text(item.reason)
            }
            .help(branchSpaceCompactPath(item.path))
        }
    }
}

private struct ReviewFooter: View {
    @Environment(AppModel.self) private var model
    let review: CleanupReview
    let summary: CleanupTrustSummary
    let isExecuting: Bool
    let onExecute: () -> Void

    var body: some View {
        HStack(spacing: BSSpacing.m) {
            Button("Cancel") { model.closeCleanupSheet(id: review.id) }
                .keyboardShortcut(.cancelAction)
                .disabled(isExecuting)
            Spacer()
            if isExecuting {
                progress
                    .transition(.opacity)
            }
            Button(action: onExecute) {
                Text(summary.isEmpty ? "Move to Trash" : "Move \(branchSpaceFormatBytes(summary.bytes)) to Trash")
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(summary.isEmpty || isExecuting || model.isPuttingBack)
            .accessibilityIdentifier("review-move-to-trash")
        }
        .controlSize(.large)
        .padding(.horizontal, BSSpacing.xl)
        .padding(.vertical, BSSpacing.l)
        .bsAnimation(BSMotion.snappy, value: isExecuting)
    }

    private var progress: some View {
        let progress = model.cleanupProgress
        let total = max(progress?.total ?? summary.candidateCount, 1)
        let completed = min(progress?.completed ?? 0, total)
        return HStack(spacing: BSSpacing.s) {
            ProgressView(value: Double(completed), total: Double(total))
                .progressViewStyle(.linear)
                .frame(width: 120)
            Text("Moving \(completed) of \(total)")
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(completed)))
        }
        .accessibilityElement(children: .combine)
    }
}
