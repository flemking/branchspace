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
    @FocusState private var isSearchFocused: Bool
    @FocusState private var isTableFocused: Bool
    /// The width the table's columns are laid out for; follows the real width once a resize settles.
    @State private var layoutWidth: CGFloat = 0
    @State private var pendingLayout: Task<Void, Never>?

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

        // On macOS 26 the table scrolls under the floating inspector, and NSTableView sizes its columns for that covered
        // part too, which pushed the last columns out of sight. The geometry proxy reports only the visible width, so
        // the table computes its column widths from that. Column widths don't update in place, so the table is laid
        // out again once a resize settles (not on every step of a drag), and keeps keyboard focus when it is.
        GeometryReader { proxy in
            ZStack {
                if layoutWidth > 200 {
                    WorktreesTable(
                        sections: sections,
                        grouping: model.worktreeGrouping,
                        selection: $model.worktreeSelection,
                        sortOrder: $sortOrder,
                        availableWidth: layoutWidth
                    )
                    .focused($isTableFocused)
                    .id(WorktreesTable.layoutKey(width: layoutWidth, grouping: model.worktreeGrouping))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .onChange(of: proxy.size.width, initial: true) { _, width in scheduleLayout(for: width) }
        }
        .overlay {
            if sections.isEmpty {
                emptyState(snapshot: snapshot, query: worktreeQuery)
            }
        }
        .bsBottomBar {
            WorktreesStatusBar(rows: sections.flatMap(\.rows), snapshot: snapshot)
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Branches, repositories, paths")
        .searchFocused($isSearchFocused)
        .onChange(of: isSearchFocused) { _, focused in model.isSearchFieldFocused = focused }
        .onChange(of: model.searchFocusRequest) { isSearchFocused = true }
        .onDisappear { model.isSearchFieldFocused = false }
        // Actions work on what is selected and visible: a search or filter that hides a selected row deselects it, so
        // Review Cleanup can never include a worktree the user can't see.
        .onChange(of: sections.flatMap { $0.rows.map(\.id) }, initial: true) { _, visibleIDs in
            let visible = Set(visibleIDs)
            if !model.worktreeSelection.isSubset(of: visible) {
                model.worktreeSelection.formIntersection(visible)
            }
        }
        .toolbar { WorktreesToolbar() }
        .inspector(isPresented: model.inspectorBinding(hasSelection: !model.worktreeSelection.isEmpty)) {
            WorktreeInspector()
                .inspectorColumnWidth(min: 270, ideal: 310, max: 400)
        }
    }

    private func scheduleLayout(for width: CGFloat) {
        pendingLayout?.cancel()
        guard layoutWidth > 0 else {
            layoutWidth = width
            return
        }
        guard abs(width - layoutWidth) >= 8 else { return }
        pendingLayout = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let hadFocus = isTableFocused
            layoutWidth = width
            if hadFocus {
                try? await Task.sleep(for: .milliseconds(50))
                isTableFocused = true
            }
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
                    detail: "Add a folder that contains Git repositories or JavaScript projects.",
                    actionTitle: "Add Folder…",
                    action: { model.chooseAdditionalLocations() }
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
    let availableWidth: CGFloat

    /// How much room the table has. Columns drop in priority order as it narrows, like Mail and Finder: first the
    /// repository folds under the branch and the size goes, then the last activity.
    private enum Density {
        case full, compact, narrow

        init(width: CGFloat) {
            self = width >= 720 ? .full : width >= 520 ? .compact : .narrow
        }
    }

    private var density: Density { Density(width: availableWidth) }
    private var layout: Layout { Layout(width: availableWidth, density: density, showsRepository: grouping == .none) }

    /// Changes when the columns need laying out again: a new settled width or grouping.
    static func layoutKey(width: CGFloat, grouping: WorktreeGrouping) -> String {
        "\(Int(width))-\(grouping.rawValue)"
    }

    /// Column widths for the visible width: the numeric columns are fixed, and Branch (with Repository, when shown)
    /// shares what is left, so the last column ends at the visible edge.
    private struct Layout {
        static let status: CGFloat = 124
        static let statusSymbol: CGFloat = 40
        static let activity: CGFloat = 108
        static let size: CGFloat = 76
        static let recoverable: CGFloat = 96
        /// Cell spacing per column, and the table's own insets.
        static let perColumn: CGFloat = 17
        static let chrome: CGFloat = 32

        let branch: CGFloat
        let repository: CGFloat

        init(width: CGFloat, density: Density, showsRepository: Bool) {
            let fixed: [CGFloat] = switch density {
            case .full: [Self.status, Self.activity, Self.size, Self.recoverable]
            case .compact: [Self.status, Self.activity, Self.recoverable]
            case .narrow: [Self.statusSymbol, Self.recoverable]
            }
            let flexibleCount: CGFloat = density == .full && showsRepository ? 2 : 1
            let remaining = width - fixed.reduce(0, +) - (CGFloat(fixed.count) + flexibleCount) * Self.perColumn - Self.chrome
            if flexibleCount == 2 {
                repository = max(90, (remaining * 0.36).rounded(.down))
                branch = max(120, remaining - repository)
            } else {
                repository = 0
                branch = max(120, remaining.rounded(.down))
            }
        }
    }

    var body: some View {
        Table(of: WorktreeRow.self, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Branch", value: \.branchName) { row in
                BranchCell(row: row, showsRepository: density != .full && grouping == .none)
            }
            .width(min: 120, ideal: layout.branch, max: layout.branch)

            // Grouped, the repository is the section header; narrow, it rides under the branch.
            if density == .full && grouping == .none {
                TableColumn("Repository", value: \.repositoryName) { row in
                    Text(row.repositoryName).lineLimit(1).truncationMode(.middle)
                }
                .width(min: 90, ideal: layout.repository, max: layout.repository)
            }

            TableColumn(density == .narrow ? "" : "Status", value: \.stateRank) { row in
                StatusCell(row: row, symbolsOnly: density == .narrow)
            }
            .width(density == .narrow ? Layout.statusSymbol : Layout.status)

            if density != .narrow {
                TableColumn("Last Activity", value: \.lastActivity) { row in
                    Text(branchSpaceActivity(row.lastActivity))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .width(Layout.activity)
            }

            if density == .full {
                TableColumn("Size", value: \.totalBytes) { row in
                    SizeLabel(bytes: row.totalBytes)
                        .foregroundStyle(.secondary)
                }
                .width(Layout.size)
                .alignment(.trailing)
            }

            TableColumn("Recoverable", value: \.reclaimableBytes) { row in
                SizeLabel(bytes: row.reclaimableBytes, role: .reclaimable)
                    .fontWeight(.medium)
            }
            .width(Layout.recoverable)
            .alignment(.trailing)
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
    /// When the repository column is hidden for room, its name rides under the branch.
    var showsRepository = false

    var body: some View {
        Label {
            if showsRepository {
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.branchName).lineLimit(1).truncationMode(.middle)
                    Text(row.repositoryName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } else {
                Text(row.branchName)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        } icon: {
            Image(systemName: row.isGitWorktree ? "arrow.triangle.branch" : "folder")
                .foregroundStyle(.secondary)
        }
        .help(row.compactPath)
    }
}

private struct StatusCell: View {
    let row: WorktreeRow
    /// In the narrowest layout the state is its symbol alone; the word moves to the tooltip.
    var symbolsOnly = false

    var body: some View {
        HStack(spacing: BSSpacing.s) {
            if symbolsOnly {
                Image(systemName: row.state.badge.systemImage)
                    .foregroundStyle(row.state.badge.tint)
                    .help(row.state.displayName)
                    .accessibilityLabel(row.state.displayName)
            } else {
                StatusBadge(state: row.state, style: .inline)
            }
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
            .disabled(model.worktreeSelection.isEmpty)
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
