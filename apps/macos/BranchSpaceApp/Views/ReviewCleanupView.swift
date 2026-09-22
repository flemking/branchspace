import SwiftUI
import SafetyEngine

struct ReviewCleanupView: View {
    @Environment(AppModel.self) private var model
    let review: CleanupReview
    /// Set after a run that needs attention: the sheet then shows the results instead of the review.
    let results: CleanupResults?
    @State private var isApplying = false
    @State private var isProtectedExpanded = false

    /// True from the moment Move to Trash is pressed until the run ends. Nothing can close the sheet meanwhile.
    private var isExecuting: Bool { isApplying || model.isExecutingCleanup }

    private var primaryPlan: CleanupPlan { review.items[0].plan }
    private var reviewCandidates: [ReviewCandidate] {
        review.items.flatMap { item in
            item.plan.candidates.map { ReviewCandidate(item: item, candidate: $0) }
        }
    }

    var body: some View {
        Group {
            if let results {
                CleanupResultsView(sheetID: review.id, results: results)
            } else {
                reviewBody
            }
        }
        // Covers Esc and every other way a sheet can be dismissed; Cancel is disabled too.
        .interactiveDismissDisabled(isExecuting)
    }

    private var reviewBody: some View {
        ZStack {
            BranchSpaceCanvas()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    BranchSpaceReveal {
                        HStack(alignment: .top, spacing: 13) {
                            Image(systemName: "sparkles")
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(BranchSpacePalette.purpleGradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            VStack(alignment: .leading, spacing: 5) {
                                Text(review.items.count == 1 ? "Review cleanup" : "Review selected cleanups")
                                    .font(.system(size: 26, weight: .bold, design: .rounded))
                                Text(review.items.count == 1
                                    ? "A calm final check before BranchSpace changes anything."
                                    : "One review for every selected worktree, before anything changes.")
                                    .font(.subheadline)
                                    .foregroundStyle(BranchSpacePalette.muted)
                            }
                            Spacer()
                            BranchSpaceStatusPill(
                                review.items.count == 1 ? (primaryPlan.mode == .trash ? "Move to Trash" : "Hibernate") : "\(review.items.count) projects",
                                tint: BranchSpacePalette.purple,
                                systemImage: "trash"
                            )
                        }
                    }

                    BranchSpaceReveal(delay: 0.07) {
                        BranchSpaceGlassCard(tint: BranchSpacePalette.purple) {
                            HStack(spacing: 18) {
                                ZStack {
                                    Circle()
                                        .stroke(BranchSpacePalette.track, lineWidth: 10)
                                    Circle()
                                        .trim(from: 0, to: review.candidateCount == 0 ? 0 : 0.76)
                                        .stroke(BranchSpacePalette.purpleGradient, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                    Image(systemName: "arrow.down.to.line")
                                        .font(.title3.weight(.semibold))
                                        .foregroundStyle(BranchSpacePalette.purple)
                                }
                                .frame(width: 86, height: 86)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(branchSpaceFormatBytes(review.estimatedBytes))
                                        .font(.system(size: 25, weight: .bold, design: .rounded))
                                        .foregroundStyle(BranchSpacePalette.ink)
                                        .contentTransition(.numericText())
                                    Text(review.candidateCount == 0 ? "No approved generated data" : "estimated recovery")
                                        .font(.subheadline)
                                        .foregroundStyle(BranchSpacePalette.muted)
                                    if review.items.count > 1 {
                                        Text("\(review.candidateCount) approved paths across \(review.items.count) projects")
                                            .font(.caption)
                                            .foregroundStyle(BranchSpacePalette.muted)
                                    }
                                    Text("Trash must be emptied to reclaim disk space.")
                                        .font(.caption)
                                        .foregroundStyle(BranchSpacePalette.muted)
                                }
                                Spacer()
                            }
                            .padding(20)
                        }
                    }

                    if review.candidateCount == 0 {
                        BranchSpaceGlassCard(tint: BranchSpacePalette.teal) {
                            BranchSpaceEmptyState(
                                title: "Nothing safe to clean",
                                detail: "BranchSpace did not find approved generated paths in this project.",
                                systemImage: "checkmark.shield"
                            )
                            .padding(.horizontal, 20)
                        }
                    } else {
                        BranchSpaceReveal(delay: 0.12) {
                            BranchSpaceGlassCard(tint: BranchSpacePalette.purple) {
                                VStack(alignment: .leading, spacing: 14) {
                                    BranchSpaceSectionHeader(
                                        title: "You are about to remove",
                                        subtitle: review.items.count == 1
                                            ? "Only these generated paths are included in the plan."
                                            : "Only these generated paths are included across the selected worktrees.",
                                        systemImage: "trash"
                                    )
                                    ForEach(reviewCandidates) { item in
                                        CleanupCandidateRow(
                                            candidate: item.candidate,
                                            projectLabel: review.items.count > 1 ? "\(item.item.project.repositoryName) · \(item.item.project.branchName)" : nil
                                        )
                                    }
                                }
                                .padding(20)
                            }
                        }
                    }

                    BranchSpaceReveal(delay: 0.17) {
                        BranchSpaceGlassCard(tint: BranchSpacePalette.teal) {
                            VStack(alignment: .leading, spacing: 12) {
                                BranchSpaceSectionHeader(
                                    title: "You keep",
                                    subtitle: "Protected paths are never cleanup candidates.",
                                    systemImage: "checkmark.shield"
                                )
                                Label("Source code, Git history, and branches", systemImage: "checkmark.circle.fill")
                                Label("Lockfiles, environment files, and project configuration", systemImage: "checkmark.circle.fill")
                                Label("Symlink boundaries and active projects", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(BranchSpacePalette.muted)
                                if !review.items.flatMap(\.plan.protectedReasons).isEmpty {
                                    DisclosureGroup(isExpanded: $isProtectedExpanded) {
                                        VStack(alignment: .leading, spacing: 12) {
                                            ForEach(review.items) { item in
                                                if !item.plan.protectedReasons.isEmpty {
                                                    VStack(alignment: .leading, spacing: 6) {
                                                        if review.items.count > 1 {
                                                            Text("\(item.project.repositoryName) · \(item.project.branchName)")
                                                                .font(.caption.weight(.semibold))
                                                                .foregroundStyle(BranchSpacePalette.ink)
                                                        }
                                                        ForEach(item.plan.protectedReasons) { reason in
                                                            Text("\(reason.path.lastPathComponent): \(reason.reason)")
                                                                .font(.caption)
                                                                .foregroundStyle(BranchSpacePalette.muted)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        .padding(.top, 5)
                                    } label: {
                                        Text("Show protected paths (\(review.items.flatMap(\.plan.protectedReasons).count))")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(BranchSpacePalette.blue)
                                    }
                                }
                            }
                            .foregroundStyle(BranchSpacePalette.ink.opacity(0.78))
                            .padding(20)
                        }
                    }
                }
                .padding(26)
            }
            .scrollIndicators(.hidden)
        }
        .frame(minWidth: 650, minHeight: 650)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                Button("Cancel") { model.closeCleanupSheet(id: review.id) }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.bordered)
                    .disabled(isExecuting)
                Spacer()
                if isExecuting {
                    executionProgress
                }
                Button {
                    isApplying = true
                    Task { @MainActor in
                        await Task.yield()
                        await model.executeCurrentReview()
                        isApplying = false
                    }
                } label: {
                    Label("Move to Trash", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(BranchSpacePalette.purple)
                .disabled(review.candidateCount == 0 || isExecuting || model.isPuttingBack)
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 15)
            .background(.regularMaterial)
            .overlay(alignment: .top) { Divider().opacity(0.35) }
        }
    }
}

extension ReviewCleanupView {
    /// "Moving to Trash… 3 of 7" with a determinate bar, counted in folders across the whole review.
    private var executionProgress: some View {
        let progress = model.cleanupProgress
        let total = max(progress?.total ?? review.candidateCount, 1)
        let completed = min(progress?.completed ?? 0, total)
        return HStack(spacing: 10) {
            ProgressView(value: Double(completed), total: Double(total))
                .progressViewStyle(.linear)
                .tint(BranchSpacePalette.purple)
                .frame(width: 140)
            Text("Moving to Trash… \(completed) of \(total)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(BranchSpacePalette.muted)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct CleanupCandidateRow: View {
    let candidate: CleanupCandidate
    let projectLabel: String?
    @State private var isHovering = false

    init(candidate: CleanupCandidate, projectLabel: String? = nil) {
        self.candidate = candidate
        self.projectLabel = projectLabel
    }

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: "shippingbox.fill")
                .foregroundStyle(BranchSpacePalette.purple)
                .frame(width: 30, height: 30)
                .background(BranchSpacePalette.purple.opacity(0.11), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                if let projectLabel {
                    Text(projectLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(BranchSpacePalette.purple)
                        .lineLimit(1)
                }
                Text(candidate.path.lastPathComponent)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BranchSpacePalette.ink)
                Text(candidate.reason)
                    .font(.caption)
                    .foregroundStyle(BranchSpacePalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Text(branchSpaceFormatBytes(candidate.estimatedBytes))
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(BranchSpacePalette.ink.opacity(0.75))
        }
        .padding(10)
        .background(isHovering ? BranchSpacePalette.hoverFillActive : BranchSpacePalette.hoverFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .onHover { hovering in
            withAnimation(BranchSpaceMotion.hover) { isHovering = hovering }
        }
    }
}

private struct ReviewCandidate: Identifiable {
    let item: CleanupReviewItem
    let candidate: CleanupCandidate

    var id: String { "\(item.id):\(candidate.id)" }
}
