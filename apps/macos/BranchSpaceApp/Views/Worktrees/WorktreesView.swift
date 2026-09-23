import AppKit
import SwiftUI
import BranchSpaceModels

/// Every worktree and local project in a native table: sortable, multi-select, grouped by repository, with the
/// inspector beside it and a status bar underneath. Review Cleanup works on the selection from the toolbar, the
/// context menu, the Worktree menu (⌘⌫) and the Delete key.
struct WorktreesView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var sortOrder = [KeyPathComparator(\WorktreeRow.reclaimableBytes, order: .reverse)]
    @SceneStorage("BranchSpace.worktrees.columns.v2") private var columns = TableColumnCustomization<WorktreeRow>()
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        @Bindable var model = model
        let snapshot = model.presenter.snapshot
        let worktreeQuery = WorktreeQuery(text: query, filter: model.worktreeFilter)
        let sections = WorktreeListPresentation.sections(
            in: snapshot,
            query: worktreeQuery,
            sortOrder: sortOrder,
            grouping: model.worktreeGrouping
        )

        WorktreesTable(
            sections: sections,
            grouping: model.worktreeGrouping,
            selection: $model.worktreeSelection,
            sortOrder: $sortOrder,
            columns: $columns
        )
        .overlay {
            if sections.isEmpty {
                emptyState(snapshot: snapshot, query: worktreeQuery)
            }
        }
        .safeAreaBar(edge: .bottom) {
            WorktreesStatusBar(rows: sections.flatMap(\.rows), snapshot: snapshot)
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Branches, repositories, paths")
        .searchFocused($isSearchFocused)
        .onChange(of: isSearchFocused) { _, focused in model.isSearchFieldFocused = focused }
        .onChange(of: model.searchFocusRequest) { isSearchFocused = true }
        .onChange(of: model.worktreeGrouping, initial: true) { _, grouping in
            // The repository column repeats the group header when grouped.
            columns[visibility: "repository"] = grouping == .repository ? .hidden : .visible
        }
        .onDisappear { model.isSearchFieldFocused = false }
        .toolbar { WorktreesToolbar() }
        .inspector(isPresented: $model.isInspectorPresented) {
            WorktreeInspector()
                .inspectorColumnWidth(min: 270, ideal: 310, max: 400)
        }
    }

    @ViewBuilder
    private func emptyState(snapshot: WorkspaceSnapshot, query: WorktreeQuery) -> some View {
        if snapshot.isEmpty && model.isScanning {
            ContentUnavailableView(
                "Finding worktrees",
                systemImage: "arrow.triangle.branch",
                description: Text("Rows appear here as each project is measured.")
            )
        } else {
            switch WorktreesEmptyState.resolve(queryIsEmpty: query.trimmedText.isEmpty, filter: query.filter) {
            case .trulyEmpty:
                BSEmptyState(
                    title: "No projects found",
                    systemImage: "folder.badge.questionmark",
                    detail: "Choose a folder that contains Git repositories or JavaScript projects.",
                    actionTitle: "Choose Folder…",
                    action: { model.chooseRoot() }
                )
            case .searchEmpty:
                ContentUnavailableView.search(text: query.trimmedText)
            case .filteredEmpty(let filter):
                BSEmptyState(
                    title: "No \(filter.title.lowercased()) worktrees",
                    systemImage: filter.systemImage,
                    detail: "Nothing here matches this filter.",
                    actionTitle: "Show All",
                    action: { model.worktreeFilter = .all }
                )
            }
        }
    }
}

// MARK: - Table

private struct WorktreesTable: View {
    @Environment(AppModel.self) private var model
    let sections: [WorktreeSection]
    let grouping: WorktreeGrouping
    @Binding var selection: Set<String>
    @Binding var sortOrder: [KeyPathComparator<WorktreeRow>]
    @Binding var columns: TableColumnCustomization<WorktreeRow>

    var body: some View {
        Table(of: WorktreeRow.self, selection: $selection, sortOrder: $sortOrder, columnCustomization: $columns) {
            TableColumn("Branch", value: \.branchName) { row in
                BranchCell(row: row)
            }
            .width(min: 160, ideal: 240)
            .customizationID("branch")
            .disabledCustomizationBehavior(.visibility)

            TableColumn("Repository", value: \.repositoryName) { row in
                Text(row.repositoryName).lineLimit(1).truncationMode(.middle)
            }
            .width(min: 90, ideal: 150, max: 260)
            .customizationID("repository")

            TableColumn("Status", value: \.stateRank) { row in
                StatusCell(row: row)
            }
            .width(min: 110, ideal: 128, max: 180)
            .customizationID("status")

            TableColumn("Last Activity", value: \.lastActivity) { row in
                Text(branchSpaceActivity(row.lastActivity))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 90, ideal: 108, max: 140)
            .customizationID("activity")

            TableColumn("Size", value: \.totalBytes) { row in
                SizeLabel(bytes: row.totalBytes)
                    .foregroundStyle(.secondary)
            }
            .width(min: 64, ideal: 76, max: 110)
            .alignment(.trailing)
            .customizationID("size")

            TableColumn("Recoverable", value: \.reclaimableBytes) { row in
                SizeLabel(bytes: row.reclaimableBytes, role: .reclaimable)
                    .fontWeight(.medium)
            }
            .width(min: 84, ideal: 96, max: 130)
            .alignment(.trailing)
            .customizationID("recoverable")
        } rows: {
            if grouping == .repository {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.rows) { row in
                            TableRow(row)
                        }
                    } header: {
                        GroupHeader(section: section)
                    }
                }
            } else {
                ForEach(sections.flatMap(\.rows)) { row in
                    TableRow(row)
                }
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            WorktreeContextMenu(ids: ids)
        } primaryAction: { ids in
            selection = ids
            model.isInspectorPresented = true
        }
        .onDeleteCommand { reviewSelection() }
        .onExitCommand { selection.removeAll() }
        .bsAnimation(BSMotion.stream, value: sections.map(\.rows.count))
        .accessibilityIdentifier("worktrees-table")
    }

    private func reviewSelection() {
        guard !model.isBuildingCleanupReview, !model.isExecutingCleanup else { return }
        let projects = model.selectedWorktrees
        guard !projects.isEmpty else { return }
        model.buildPlans(for: projects)
    }
}

private struct GroupHeader: View {
    let section: WorktreeSection

    var body: some View {
        HStack(spacing: BSSpacing.s) {
            Image(systemName: section.isLocal ? "folder" : "shippingbox")
                .foregroundStyle(.secondary)
            Text(section.title)
                .fontWeight(.semibold)
            Text("\(section.rows.count)")
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer()
            if section.reclaimableBytes > 0 {
                SizeLabel(bytes: section.reclaimableBytes, role: .reclaimable)
                    .font(.subheadline)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct BranchCell: View {
    let row: WorktreeRow

    var body: some View {
        Label {
            Text(row.branchName)
                .lineLimit(1)
                .truncationMode(.middle)
        } icon: {
            Image(systemName: row.isGitWorktree ? "arrow.triangle.branch" : "folder")
                .foregroundStyle(.secondary)
        }
        .help(row.compactPath)
    }
}

private struct StatusCell: View {
    let row: WorktreeRow

    var body: some View {
        HStack(spacing: BSSpacing.s) {
            StatusBadge(state: row.state, style: .inline)
            ForEach(row.badges, id: \.title) { badge in
                Image(systemName: badge.systemImage)
                    .foregroundStyle(badge.tint)
                    .help(badge.detail)
                    .accessibilityLabel(badge.title)
            }
        }
    }
}

private struct WorktreeContextMenu: View {
    @Environment(AppModel.self) private var model
    let ids: Set<String>

    private var projects: [ProjectRecord] {
        model.presenter.snapshot.rows.compactMap { ids.contains($0.id) ? model.presenter.snapshot.projectsByID[$0.id] : nil }
    }

    var body: some View {
        let projects = projects
        if !projects.isEmpty {
            Button(projects.count == 1 ? "Review Cleanup…" : "Review Cleanup for \(projects.count) Worktrees…") {
                model.buildPlans(for: projects)
            }
            .disabled(model.isBuildingCleanupReview || model.isExecutingCleanup)
            Divider()
            Button("Reveal in Finder") { projects.forEach(model.openProject) }
            if projects.count == 1, let project = projects.first {
                Button("Open in Terminal") { model.openTerminal(project) }
            }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(projects.map(\.path.path).joined(separator: "\n"), forType: .string)
            }
        }
    }
}

// MARK: - Toolbar

private struct WorktreesToolbar: ToolbarContent {
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        @Bindable var model = model
        ToolbarItem {
            Menu {
                Picker("Show", selection: $model.worktreeFilter) {
                    ForEach(WorktreeFilter.allCases) { filter in
                        Label(filter.title, systemImage: filter.systemImage).tag(filter)
                    }
                }
                .pickerStyle(.inline)
                Picker("Group", selection: $model.worktreeGrouping) {
                    ForEach(WorktreeGrouping.allCases) { grouping in
                        Text(grouping.title).tag(grouping)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(
                    "Filter",
                    systemImage: model.worktreeFilter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill"
                )
            }
            .help(model.worktreeFilter == .all ? "Filter and group worktrees" : "Showing \(model.worktreeFilter.title.lowercased()) worktrees")
        }

        ToolbarItem {
            Button {
                model.buildPlans(for: model.selectedWorktrees)
            } label: {
                Label("Review Cleanup", systemImage: "trash")
            }
            .disabled(model.worktreeSelection.isEmpty || model.isBuildingCleanupReview || model.isExecutingCleanup)
            .help("Review a cleanup of the selected worktrees before anything changes (⌘⌫)")
        }

        ToolbarSpacer(.fixed)

        ToolbarItem {
            Button {
                model.isInspectorPresented.toggle()
            } label: {
                Label("Inspector", systemImage: "sidebar.trailing")
            }
            .help(model.isInspectorPresented ? "Hide the inspector (⌥⌘I)" : "Show the inspector (⌥⌘I)")
        }
    }
}

// MARK: - Status bar

/// A Finder-style status line: what's showing and what's recoverable, or what the selection adds up to.
private struct WorktreesStatusBar: View {
    @Environment(AppModel.self) private var model
    let rows: [WorktreeRow]
    let snapshot: WorkspaceSnapshot

    var body: some View {
        let selected = rows.filter { model.worktreeSelection.contains($0.id) }
        HStack(spacing: BSSpacing.m) {
            if selected.isEmpty {
                Text("\(rows.count) \(rows.count == 1 ? "worktree" : "worktrees")")
                Text("·").foregroundStyle(.tertiary)
                SizeLabel(bytes: rows.reduce(0) { $0 + $1.reclaimableBytes }, role: .reclaimable)
                Text("recoverable")
            } else {
                Text("\(selected.count) selected")
                Text("·").foregroundStyle(.tertiary)
                SizeLabel(bytes: selected.reduce(0) { $0 + $1.reclaimableBytes }, role: .reclaimable)
                Text("recoverable")
            }
            Spacer()
            if model.isBuildingCleanupReview {
                ProgressView().controlSize(.small)
                Text("Preparing review…")
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .padding(.horizontal, BSSpacing.l)
        .frame(height: 28)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
