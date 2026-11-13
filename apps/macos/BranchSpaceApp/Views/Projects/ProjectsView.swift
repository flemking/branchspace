import AppKit
import SwiftUI
import BranchSpaceModels

/// Projects: every scanned project and worktree. Map plots what each could give back against how long it has been
/// idle, with the idle ones already selected; List is the Worktrees table. The folders being scanned live here too,
/// and folders dropped anywhere on the page are added to them.
struct ProjectsView: View {
    @Environment(AppModel.self) private var model
    /// The map's picks; nil until the user changes them, so the idle default follows a running scan.
    @State private var picked: Set<String>?
    @State private var isDropTargeted = false

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.projectsViewMode {
            case .map: ProjectsMap(picked: $picked)
            case .list: WorktreesView()
            }
        }
        .toolbar {
            ToolbarItem {
                BSViewModePicker(mode: $model.projectsViewMode)
            }
            ToolbarItem {
                AddFolderButton()
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.addLocations(urls)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: BSRadiusV2.card, style: .continuous)
                    .strokeBorder(BSColor.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(BSSpacing.s)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .bsAnimation(BSMotion.snappy, value: isDropTargeted)
    }
}

/// "Add Folder…", with the Pro badge while a second folder needs Pro.
private struct AddFolderButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.chooseAdditionalLocations()
        } label: {
            HStack(spacing: BSSpacing.xs) {
                Text("Add Folder…")
                if !model.isPro { ProBadge() }
            }
        }
        .help("Scan another folder too (⌘O). You can also drop folders on this page.")
        .accessibilityLabel("Add Folder…")
        .accessibilityIdentifier("projects-add-folder")
    }
}

// MARK: - Map

private struct ProjectsMap: View {
    @Environment(AppModel.self) private var model
    @Binding var picked: Set<String>?
    @State private var hovered: String?
    @State private var showsChecklist = false

    var body: some View {
        let snapshot = model.presenter.snapshot
        let shown = snapshot.largestReclaimable
        let selectedIDs = ProjectsMapPresentation.effectiveSelection(picked: picked, shown: shown)
        let selectedRows = shown.filter { selectedIDs.contains($0.id) }
        let page = ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !snapshot.isEmpty {
                    SummaryStrip(totals: snapshot.totals)
                }
                if !snapshot.issues.isEmpty {
                    ScanIssuesCallout(issues: snapshot.issues)
                }
                if snapshot.isEmpty {
                    if model.isScanning {
                        VStack(spacing: BSSpacing.m) {
                            ProgressView()
                            Text("Finding projects…").font(BSType.title)
                            Text("Bubbles appear as each project is measured.").font(BSType.meta).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 280)
                        .bsCard(radius: BSRadiusV2.hero)
                    } else {
                        BSEmptyState(
                            title: "No projects found",
                            systemImage: "folder.badge.questionmark",
                            detail: "BranchSpace didn't find Git repositories or JavaScript projects here. Add the folders where your projects live.",
                            actionTitle: "Add Folder…",
                            action: { model.chooseAdditionalLocations() }
                        )
                        .frame(maxWidth: .infinity, minHeight: 320)
                    }
                } else if shown.isEmpty {
                    VStack(spacing: BSSpacing.s) {
                        Image(systemName: "checkmark.circle").font(.largeTitle).foregroundStyle(BSKindColor.free)
                        Text(model.isScanning ? "Nothing to clean so far" : "Nothing to clean").font(BSType.section)
                        Text("No project here holds build output or dependencies BranchSpace can remove.")
                            .font(BSType.meta).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220)
                    .bsCard(radius: BSRadiusV2.hero)
                } else {
                    plotCard(shown: shown, total: snapshot.totals.projectCount, selectedIDs: selectedIDs)
                    if !selectedRows.isEmpty { selectedList(selectedRows, snapshot: snapshot) }
                    largestList(shown: shown, selectedIDs: selectedIDs, snapshot: snapshot)
                }
                FoldersCard()
            }
            .padding(.horizontal, BSSpacing.xl)
            .padding(.top, BSSpacing.l)
            .padding(.bottom, BSSpacing.xxxl)
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .bsPage()

        if shown.isEmpty {
            page
        } else {
            let bytes = selectedRows.reduce(UInt64(0)) { $0 + $1.reclaimableBytes }
            page.bsActionBar(
                count: "\(ProjectsMapPresentation.projectCount(selectedRows.count)) selected",
                note: model.isScanning
                    ? "Available when the scan finishes"
                    : selectedRows.isEmpty
                        ? "Nothing selected. Click a bubble, or Select all idle."
                        : ProjectsMapPresentation.note(for: selectedRows),
                title: model.isBuildingCleanupReview ? "Preparing Review…" : "Clean \(branchSpaceFormatBytes(bytes))",
                isEnabled: !selectedRows.isEmpty && !model.isScanning && !model.isBuildingCleanupReview && !model.isExecutingCleanup
            ) {
                // The same review Worktrees opens: folders go to the Trash (Put Back works), nothing moves until confirmed.
                model.buildPlans(for: selectedRows.compactMap { snapshot.projectsByID[$0.id] })
            }
        }
    }

    private func toggle(_ id: String, in selectedIDs: Set<String>) {
        var next = selectedIDs
        if next.contains(id) { next.remove(id) } else { next.insert(id) }
        picked = next
    }

    private func plotCard(shown: [WorktreeRow], total: Int, selectedIDs: Set<String>) -> some View {
        let now = Date()
        let idle = ProjectsMapPresentation.defaultSelection(shown)
        let points = shown.map { row in
            let size = branchSpaceFormatBytes(row.reclaimableBytes)
            let activity = branchSpaceActivity(row.lastActivity)
            let isSelected = selectedIDs.contains(row.id)
            return BubblePoint(
                id: row.id,
                x: ProjectsMapPresentation.daysSince(row.lastActivity, now: now),
                y: Double(row.reclaimableBytes),
                color: row.state.badge.tint,
                isSelected: isSelected,
                label: "\(row.repositoryName), \(row.branchName), \(size), last change \(activity)\(isSelected ? ", selected" : "")",
                detail: [
                    "\(row.repositoryName) · \(row.branchName)",
                    "\(size) · \(activity)",
                    ProjectsMapPresentation.whatGoes(model.presenter.snapshot.projectsByID[row.id])
                ]
            )
        }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: BSSpacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Size vs. last change").font(BSType.title)
                    Text(shown.count < total
                         ? "The \(shown.count) largest of \(ProjectsMapPresentation.projectCount(total))"
                         : "All \(ProjectsMapPresentation.projectCount(total))")
                        .font(BSType.meta)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: BSSpacing.s)
                Button("Select all idle") { picked = idle }
                    .disabled(idle.isEmpty || idle == selectedIDs)
                Button("Clear") { picked = [] }
                    .disabled(selectedIDs.isEmpty)
            }
            .buttonBorderShape(.capsule)

            BubblePlot(
                points: points,
                zoneStart: Double(ProjectsMapPresentation.idleDays),
                zoneLabel: "Idle · \(ProjectsMapPresentation.idleDays)+ days",
                height: 340,
                onToggle: { toggle($0, in: selectedIDs) },
                hovered: $hovered
            )
            .accessibilityLabel("Projects by size and last change")
            .accessibilityHint("Use the list of all projects below to select by keyboard")

            HStack(spacing: 14) {
                LegendDot(color: ProjectState.active.badge.tint, text: "Active · under 7 days")
                LegendDot(color: ProjectState.recent.badge.tint, text: "Recent · 7–\(ProjectsMapPresentation.idleDays) days")
                LegendDot(color: ProjectState.dormant.badge.tint, text: "Idle · \(ProjectsMapPresentation.idleDays)+ days")
                Text("Bubble size = what can go · white ring = selected")
            }
            .font(BSType.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .bsCard(radius: BSRadiusV2.hero)
    }

    /// What the bar will clean, as on the v2 board: one row per selected project, × drops it.
    private func selectedList(_ rows: [WorktreeRow], snapshot: WorkspaceSnapshot) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { Divider().opacity(0.6) }
                HStack(spacing: 12) {
                    Circle().fill(row.state.badge.tint).frame(width: 10, height: 10)
                        .help(row.state.displayName)
                        .accessibilityLabel(row.state.displayName)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 0) {
                            Text(row.repositoryName).font(BSType.bodyMedium)
                            Text(" · \(row.branchName)").foregroundStyle(.secondary)
                        }
                        .lineLimit(1).truncationMode(.middle)
                        HStack(spacing: 0) {
                            Text(ProjectsMapPresentation.whatGoes(snapshot.projectsByID[row.id])).font(.system(.caption, design: .monospaced))
                            Text(" · \(branchSpaceActivity(row.lastActivity))")
                        }
                        .font(BSType.meta).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: BSSpacing.s)
                    Text(branchSpaceFormatBytes(row.reclaimableBytes)).font(BSType.bodyMedium).monospacedDigit()
                    Button { toggle(row.id, in: Set(rows.map(\.id))) } label: {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 24, height: 24)
                            .background(Circle().fill(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(row.repositoryName) from selection")
                    .help("Remove from selection")
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .help(row.compactPath)
            }
        }
        .bsCard(radius: BSRadiusV2.hero, padding: 0)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Selected projects")
    }

    /// Every project on the map with a checkbox, folded away: the keyboard and VoiceOver path to the selection.
    private func largestList(shown: [WorktreeRow], selectedIDs: Set<String>, snapshot: WorkspaceSnapshot) -> some View {
        DisclosureGroup(isExpanded: $showsChecklist) {
            BSList {
                ForEach(shown) { row in
                    ProjectRow(
                        row: row,
                        whatGoes: ProjectsMapPresentation.whatGoes(snapshot.projectsByID[row.id]),
                        isOn: selectedIDs.contains(row.id),
                        toggle: { toggle(row.id, in: selectedIDs) }
                    )
                }
            }
            .bsAnimation(BSMotion.stream, value: shown.map(\.id))
            .padding(.top, 8)
        } label: {
            Text("All \(ProjectsMapPresentation.projectCount(shown.count)) on the map").font(BSType.bodyMedium)
        }
    }
}

private struct LegendDot: View {
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(text)
        }
    }
}

// MARK: - Summary

/// Idle and working-on totals, and the folders listed but not scanned.
private struct SummaryStrip: View {
    @Environment(AppModel.self) private var model
    let totals: WorkspaceTotals

    var body: some View {
        let summary = ProjectsMapPresentation.summary(totals)
        let folders = model.lockedLocations + model.agentLocationSuggestions
        let unscanned = folders.count
        let size = ProjectsMapPresentation.unscannedSize(folders, map: model.mac.map)
        HStack(alignment: .top, spacing: 12) {
            StatTile(
                label: "Idle · \(ProjectsMapPresentation.projectCount(summary.idleCount))",
                value: branchSpaceFormatBytes(summary.idleBytes),
                footnote: "No changes in \(ProjectsMapPresentation.idleDays)+ days",
                color: BSColor.accent
            )
            StatTile(
                label: "Working on · \(ProjectsMapPresentation.projectCount(summary.workingCount))",
                value: branchSpaceFormatBytes(summary.workingBytes),
                footnote: "Changed in the last \(ProjectsMapPresentation.idleDays) days"
            )
            if unscanned > 0 {
                Button {
                    model.paywall = .locations
                } label: {
                    let count = unscanned == 1 ? "1 folder" : "\(unscanned) folders"
                    if let size, size.measured > 0 {
                        StatTile(
                            label: "Not scanned · \(count)",
                            value: branchSpaceFormatBytes(size.bytes),
                            footnote: size.unmeasured > 0 ? "\(size.unmeasured) not measured yet · Pro scans them all"
                                : "Free scans one folder · Pro scans them all",
                            color: BSKindColor.warning
                        )
                    } else {
                        StatTile(
                            label: "Not scanned",
                            value: count,
                            footnote: "Free scans one folder · Pro scans them all",
                            color: BSKindColor.warning
                        )
                    }
                }
                .buttonStyle(.plain)
                .help("See what BranchSpace Pro adds")
            }
        }
        .bsAnimation(BSMotion.hero, value: totals)
    }
}

// MARK: - Rows

/// One of the largest projects, with a checkbox: the keyboard and VoiceOver path to the map's selection.
private struct ProjectRow: View {
    @Environment(AppModel.self) private var model
    let row: WorktreeRow
    let whatGoes: String
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { _ in toggle() })) {
            HStack(spacing: BSSpacing.m) {
                Image(systemName: row.state.badge.systemImage)
                    .foregroundStyle(row.state.badge.tint)
                    .frame(width: 16)
                    .help(row.state.displayName)
                    .accessibilityLabel(row.state.displayName)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 0) {
                        Text(row.repositoryName).font(BSType.bodyMedium)
                        Text(" · \(row.branchName)").foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .truncationMode(.middle)
                    HStack(spacing: 0) {
                        Text(whatGoes).font(.system(.caption, design: .monospaced))
                        Text(" · \(branchSpaceActivity(row.lastActivity))")
                    }
                    .font(BSType.meta)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: BSSpacing.s)
                Text(branchSpaceFormatBytes(row.reclaimableBytes))
                    .font(BSType.bodyMedium)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .toggleStyle(.checkbox)
        .padding(.vertical, 8)
        .help(row.compactPath)
        .contextMenu {
            Button("Show in List") {
                model.worktreeFilter = .all
                model.worktreeSelection = [row.id]
                model.isInspectorPresented = true
                model.projectsViewMode = .list
            }
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([row.path]) }
        }
    }
}

// MARK: - Folders

/// The folders BranchSpace scans (formerly the sidebar's Locations), with the agent folders Pro would add.
private struct FoldersCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let locked = Set(model.lockedLocations)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Folders").font(BSType.title)
                    Text("Drop folders on this page to scan them too.").font(BSType.meta).foregroundStyle(.secondary)
                }
                Spacer()
                AddFolderButton().buttonBorderShape(.capsule)
            }
            BSList {
                ForEach(model.locations, id: \.self) { location in
                    FolderRow(location: location, canRemove: model.locations.count > 1, isLocked: locked.contains(location))
                }
                // Free: agent worktree folders found on this Mac, which Pro scans automatically.
                ForEach(model.agentLocationSuggestions, id: \.self) { folder in
                    AgentSuggestionRow(folder: folder)
                }
            }
        }
    }
}

/// One scanned folder, with Reveal, Copy Path, Add Folder and Stop Scanning in its context menu and its "…" menu.
private struct FolderRow: View {
    @Environment(AppModel.self) private var model
    let location: URL
    let canRemove: Bool
    /// Listed but not scanned: Free scans the first folder only.
    var isLocked = false

    var body: some View {
        let isAgent = AgentWorktrees.agent(for: location) != nil
        HStack(spacing: BSSpacing.m) {
            Group {
                if isLocked {
                    Button { model.paywall = .locations } label: { label(isAgent: isAgent) }
                        .buttonStyle(.plain)
                } else {
                    label(isAgent: isAgent)
                }
            }
            Spacer(minLength: BSSpacing.s)
            Menu {
                actions
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Actions for \(AgentWorktrees.displayName(for: location))")
        }
        .padding(.vertical, 8)
        .help(isLocked ? "Not scanned — Free scans one folder. Pro scans them all." : branchSpaceCompactPath(location))
        .contextMenu { actions }
    }

    private func label(isAgent: Bool) -> some View {
        HStack(spacing: BSSpacing.s) {
            Image(systemName: isLocked ? "lock" : isAgent ? "cpu" : "folder")
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(AgentWorktrees.displayName(for: location))
                .foregroundStyle(isLocked ? .secondary : .primary)
                .lineLimit(1)
            if isLocked { ProBadge() }
            Text(branchSpaceCompactPath(location))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    @ViewBuilder
    private var actions: some View {
        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([location]) }
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(location.path, forType: .string)
        }
        Divider()
        Button("Add Folder…") { model.chooseAdditionalLocations() }
        Button("Stop Scanning This Folder") { model.removeLocation(location) }
            .disabled(!canRemove || model.isScanning)
    }
}

/// An agent worktree folder found on this Mac that Free doesn't scan: a click shows what Pro adds.
private struct AgentSuggestionRow: View {
    @Environment(AppModel.self) private var model
    let folder: URL

    var body: some View {
        Button {
            model.paywall = .locations
        } label: {
            HStack(spacing: BSSpacing.s) {
                Image(systemName: "cpu").foregroundStyle(.secondary).frame(width: 18)
                Text(AgentWorktrees.displayName(for: folder)).foregroundStyle(.secondary).lineLimit(1)
                ProBadge()
                Text(branchSpaceCompactPath(folder))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 8)
        .help("\(AgentWorktrees.displayName(for: folder)) keeps worktrees in \(branchSpaceCompactPath(folder)). BranchSpace Pro scans agent folders automatically.")
        .contextMenu {
            Button("Don't Suggest This Folder") { model.dismissAgentLocation(folder) }
        }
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
                            .font(BSType.meta)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if issues.count > 6 {
                    Text("and \(issues.count - 6) more")
                        .font(BSType.meta)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, BSSpacing.s)
            .textSelection(.enabled)
        } label: {
            Label {
                Text(issues.count == 1 ? "1 path couldn't be read and was skipped" : "\(issues.count) paths couldn't be read and were skipped")
                    .font(BSType.bodyMedium)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(BSColor.warning)
            }
        }
        .bsCard(padding: 16)
    }
}
