import SwiftUI
import BranchSpaceModels

struct WorktreesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""
    @State private var filter: WorktreeFilter = .all
    @State private var compactShowsDetail = false
    @State private var selectedProjectIDs = Set<String>()

    private var visibleRepositories: [RepositoryRecord] {
        model.repositories.compactMap { repository in
            let worktrees = repository.worktrees.filter { worktree in
                guard let project = project(for: worktree) else { return false }
                return matches(project)
            }
            guard !worktrees.isEmpty else { return nil }
            return RepositoryRecord(
                id: repository.id,
                repositoryName: repository.repositoryName,
                root: repository.root,
                worktrees: worktrees
            )
        }
    }

    private var visibleLocalProjects: [ProjectRecord] {
        model.projects.filter(matches)
    }

    private var visibleWorktreeProjects: [ProjectRecord] {
        visibleRepositories
            .flatMap(\.worktrees)
            .compactMap { project(for: $0) }
    }

    private var visibleStandaloneProjects: [ProjectRecord] {
        let worktreeIDs = Set(visibleWorktreeProjects.map(\.id))
        return visibleLocalProjects.filter { !worktreeIDs.contains($0.id) }
    }

    private var visibleProjects: [ProjectRecord] {
        var seen = Set<String>()
        let worktreeProjects = visibleWorktreeProjects.filter { seen.insert($0.id).inserted }
        let standaloneProjects = visibleStandaloneProjects.filter { seen.insert($0.id).inserted }
        return worktreeProjects + standaloneProjects
    }

    private var selectedProjects: [ProjectRecord] {
        visibleProjects.filter { selectedProjectIDs.contains($0.id) }
    }

    var body: some View {
        ZStack {
            WorktreesBackdrop()

            GeometryReader { proxy in
                let presentation = WorktreesPresentation.resolve(width: proxy.size.width)

                VStack(alignment: .leading, spacing: 0) {
                    BranchSpaceReveal {
                        WorktreesHeader(compact: presentation == .compact)
                    }

                    if model.isScanning {
                        BranchSpaceReveal(delay: 0.06) {
                            ScanProgressBanner()
                                .padding(.top, 17)
                        }
                    }

                    workspace(presentation: presentation)
                        .padding(.top, 18)
                }
                .padding(.horizontal, presentation == .compact ? 16 : 28)
                .padding(.top, presentation == .compact ? 17 : 24)
                .padding(.bottom, presentation == .compact ? 16 : 26)
            }
        }
        .navigationTitle("")
        .searchable(text: $query, placement: .toolbar, prompt: "Search repositories and branches")
        .sheet(item: Binding(get: { model.currentReview }, set: { model.currentReview = $0 })) { review in
            ReviewCleanupView(review: review)
                .environment(model)
        }
        .onChange(of: model.projects) { _, projects in
            let availableIDs = Set(projects.map(\.id))
            selectedProjectIDs = selectedProjectIDs.intersection(availableIDs)
        }
    }

    @ViewBuilder
    private func workspace(presentation: WorktreesPresentation) -> some View {
        Group {
            if presentation == .compact {
                if compactShowsDetail, model.selectedProject != nil {
                    VStack(spacing: 0) {
                        HStack {
                            Button {
                                withAnimation(reduceMotion ? nil : BranchSpaceMotion.reveal) {
                                    compactShowsDetail = false
                                }
                            } label: {
                                Label("All worktrees", systemImage: "chevron.left")
                            }
                            .buttonStyle(.borderless)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BranchSpacePalette.purple)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(.thinMaterial)

                        Divider().opacity(0.42)
                        ProjectDetailView()
                    }
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                } else {
                    listPane(presentation: presentation)
                        .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
                }
            } else {
                HStack(spacing: 0) {
                    listPane(presentation: presentation)
                        .frame(
                            minWidth: presentation == .expanded ? 360 : 285,
                            idealWidth: presentation == .expanded ? 400 : 320,
                            maxWidth: presentation == .expanded ? 430 : 350
                        )

                    Divider().opacity(0.42)
                    ProjectDetailView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.86), BranchSpacePalette.purple.opacity(0.15), BranchSpacePalette.teal.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        }
        .shadow(color: BranchSpacePalette.purple.opacity(0.07), radius: 28, y: 15)
        .animation(reduceMotion ? nil : BranchSpaceMotion.reveal, value: compactShowsDetail)
        .onChange(of: presentation) { _, newValue in
            if newValue != .compact {
                compactShowsDetail = false
            }
        }
    }

    private func listPane(presentation: WorktreesPresentation) -> some View {
        VStack(spacing: 0) {
            WorktreeListToolbar(
                filter: $filter,
                resultCount: visibleProjects.count,
                selectedCount: selectedProjects.count,
                onSelectAll: selectAllVisible,
                onClearSelection: { selectedProjectIDs.removeAll() },
                onCleanSelected: cleanSelected
            )
            Divider().opacity(0.35)

            if model.isScanning && model.projects.isEmpty {
                BranchSpaceLoadingState(
                    title: "Understanding your workspaces",
                    detail: model.statusMessage,
                    progress: progressFraction,
                    systemImage: "arrow.triangle.branch"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visibleProjects.isEmpty {
                BranchSpaceEmptyState(
                    title: query.isEmpty ? "No projects found" : "No matching worktrees",
                    detail: query.isEmpty
                        ? "Choose a focused folder containing Git repositories or JavaScript projects."
                        : "Try a repository name, branch, or folder path.",
                    systemImage: query.isEmpty ? "folder.badge.questionmark" : "magnifyingglass",
                    actionTitle: query.isEmpty ? "Choose another folder" : "Clear search",
                    action: query.isEmpty ? { model.chooseRoot() } : { query = "" }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                projectList(presentation: presentation)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
    }

    private func projectList(presentation: WorktreesPresentation) -> some View {
        List {
            ForEach(visibleRepositories) { repository in
                Section {
                    ForEach(repository.worktrees) { worktree in
                        if let project = project(for: worktree) {
                            ProjectRow(
                                project: project,
                                isSelected: selectedProjectIDs.contains(project.id),
                                onSelect: { select(project, presentation: presentation) },
                                onToggleSelection: { toggleSelection(for: project) },
                                onClean: { model.buildPlan(for: project) }
                            )
                                .listRowSeparator(.hidden)
                        }
                    }
                } header: {
                    HStack(spacing: 7) {
                        Image(systemName: "cube.transparent")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(BranchSpacePalette.purple)
                        Text(repository.repositoryName)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(BranchSpacePalette.muted)
                        Spacer()
                        Text("\(repository.worktrees.count)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(BranchSpacePalette.muted)
                    }
                    .textCase(nil)
                    .padding(.top, 8)
                }
            }

            if !visibleStandaloneProjects.isEmpty {
                Section {
                    ForEach(visibleStandaloneProjects) { project in
                        ProjectRow(
                            project: project,
                            isSelected: selectedProjectIDs.contains(project.id),
                            onSelect: { select(project, presentation: presentation) },
                            onToggleSelection: { toggleSelection(for: project) },
                            onClean: { model.buildPlan(for: project) }
                        )
                        .listRowSeparator(.hidden)
                    }
                } header: {
                    HStack(spacing: 7) {
                        Image(systemName: "folder.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(BranchSpacePalette.blue)
                        Text("Local projects")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(BranchSpacePalette.muted)
                        Spacer()
                        Text("\(visibleStandaloneProjects.count)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(BranchSpacePalette.muted)
                    }
                    .textCase(nil)
                    .padding(.top, 8)
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .listRowBackground(Color.clear)
        .tint(BranchSpacePalette.purple)
    }

    private func select(_ project: ProjectRecord, presentation: WorktreesPresentation) {
        model.selectedProjectID = project.id
        guard presentation == .compact else { return }
        withAnimation(reduceMotion ? nil : BranchSpaceMotion.reveal) {
            compactShowsDetail = true
        }
    }

    private func toggleSelection(for project: ProjectRecord) {
        if selectedProjectIDs.contains(project.id) {
            selectedProjectIDs.remove(project.id)
        } else {
            selectedProjectIDs.insert(project.id)
        }
        model.selectedProjectID = project.id
    }

    private func selectAllVisible() {
        selectedProjectIDs = Set(visibleProjects.map(\.id))
        model.selectedProjectID = visibleProjects.first?.id
    }

    private func cleanSelected() {
        guard !selectedProjects.isEmpty else { return }
        model.buildPlans(for: selectedProjects)
    }

    private var progressFraction: Double? {
        guard let progress = model.scanProgress, progress.totalProjects > 0 else { return nil }
        return min(1, Double(progress.measuredProjects) / Double(progress.totalProjects))
    }

    private func project(for worktree: WorktreeRecord) -> ProjectRecord? {
        model.projects.first { $0.path.standardizedFileURL == worktree.path.standardizedFileURL }
    }

    private func matches(_ project: ProjectRecord) -> Bool {
        let matchesQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || project.repositoryName.localizedCaseInsensitiveContains(query)
            || project.branchName.localizedCaseInsensitiveContains(query)
            || project.path.path.localizedCaseInsensitiveContains(query)
        guard matchesQuery else { return false }
        switch filter {
        case .all: return true
        case .active: return project.state == .active
        case .recent: return project.state == .recent
        case .dormant: return project.state == .dormant
        }
    }
}

private enum WorktreesPresentation: Equatable {
    case compact
    case split
    case expanded

    static func resolve(width: CGFloat) -> Self {
        if width < 760 { return .compact }
        if width < 1040 { return .split }
        return .expanded
    }
}

private struct WorktreesHeader: View {
    @Environment(AppModel.self) private var model
    let compact: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                titleBlock
                Spacer()
                statusBlock
            }

            VStack(alignment: .leading, spacing: 10) {
                titleBlock
                statusBlock
            }
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Worktrees")
                .font(.system(size: compact ? 26 : 30, weight: .bold, design: .rounded))
                .foregroundStyle(BranchSpacePalette.ink)
            HStack(spacing: 7) {
                Circle()
                    .fill(BranchSpacePalette.teal)
                    .frame(width: 7, height: 7)
                Text(model.root.map(branchSpaceCompactPath) ?? "Choose a project folder")
                    .font(.subheadline)
                    .foregroundStyle(BranchSpacePalette.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    @ViewBuilder
    private var statusBlock: some View {
        if model.isScanning {
            BranchSpaceStatusPill("Updating live", tint: BranchSpacePalette.purple, systemImage: "sparkles")
        } else {
            Text("Grouped by repository")
                .font(.subheadline)
                .foregroundStyle(BranchSpacePalette.muted)
        }
    }
}

private struct ScanProgressBanner: View {
    @Environment(AppModel.self) private var model

    private var progress: Double? {
        guard let value = model.scanProgress, value.totalProjects > 0 else { return nil }
        return min(1, Double(value.measuredProjects) / Double(value.totalProjects))
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(.purple.opacity(0.12))
                    .frame(width: 34, height: 34)
                ProgressView()
                    .controlSize(.small)
                    .tint(BranchSpacePalette.purple)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Scanning locally")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(BranchSpacePalette.ink)
                    Spacer()
                    if let value = model.scanProgress {
                        Text("\(value.measuredProjects) / \(max(value.totalProjects, value.measuredProjects))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(BranchSpacePalette.muted)
                    }
                }
                Text(model.scanProgress?.currentLocation?.lastPathComponent ?? model.statusMessage)
                    .font(.caption)
                    .foregroundStyle(BranchSpacePalette.muted)
                    .lineLimit(1)
                if let progress {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(BranchSpacePalette.purple)
                }
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(BranchSpacePalette.purple.opacity(0.16), lineWidth: 1)
        }
    }
}

private struct WorktreeListToolbar: View {
    @Environment(AppModel.self) private var model
    @Binding var filter: WorktreeFilter
    let resultCount: Int
    let selectedCount: Int
    let onSelectAll: () -> Void
    let onClearSelection: () -> Void
    let onCleanSelected: () -> Void

    var body: some View {
        Group {
            if model.isBuildingCleanupReview {
                HStack(spacing: 9) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(BranchSpacePalette.purple)
                    Text("Preparing review…")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(BranchSpacePalette.purple)
                    Spacer(minLength: 4)
                    Text("Checking selected worktrees")
                        .font(.caption)
                        .foregroundStyle(BranchSpacePalette.muted)
                        .lineLimit(1)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 9) {
                        filterMenu
                        Spacer(minLength: 4)
                        if selectedCount > 0 {
                            cleanButton
                        }
                        selectionMenu
                        countLabel
                    }

                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 9) {
                            filterMenu
                            Spacer(minLength: 4)
                            countLabel
                            selectionMenu
                        }
                        if selectedCount > 0 {
                            cleanButton
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private var filterMenu: some View {
        Menu {
            Picker("Filter", selection: $filter) {
                ForEach(WorktreeFilter.allCases) { value in
                    Label(value.title, systemImage: value.systemImage).tag(value)
                }
            }
        } label: {
            Label(filter.title, systemImage: "line.3.horizontal.decrease.circle")
                .font(.subheadline.weight(.medium))
        }
        .menuStyle(.borderlessButton)
        .tint(BranchSpacePalette.purple)
    }

    private var selectionMenu: some View {
        Menu {
            Button {
                onSelectAll()
            } label: {
                Label("Select all visible", systemImage: "checkmark.circle")
            }
            .disabled(resultCount == 0 || selectedCount == resultCount)

            Button {
                onClearSelection()
            } label: {
                Label("Clear selection", systemImage: "circle")
            }
            .disabled(selectedCount == 0)
        } label: {
            Label("Select", systemImage: "checklist")
                .font(.subheadline.weight(.medium))
        }
        .menuStyle(.borderlessButton)
        .tint(BranchSpacePalette.blue)
        .help("Select all visible worktrees or clear the selection")
    }

    private var cleanButton: some View {
        Button {
            onCleanSelected()
        } label: {
            Label("Clean selected (review first)", systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .tint(BranchSpacePalette.purple)
        .help("Review cleanup for the selected worktrees")
    }

    private var countLabel: some View {
        Group {
            if selectedCount > 0 {
                Text("\(selectedCount) selected")
            } else {
                Text("\(resultCount) visible")
            }
        }
        .font(.caption)
        .foregroundStyle(BranchSpacePalette.muted)
        .lineLimit(1)
    }
}

private enum WorktreeFilter: String, CaseIterable, Identifiable {
    case all
    case active
    case recent
    case dormant

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All worktrees"
        case .active: return "Active"
        case .recent: return "Recent"
        case .dormant: return "Dormant"
        }
    }

    var systemImage: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .active: return "bolt.fill"
        case .recent: return "clock"
        case .dormant: return "moon.zzz.fill"
        }
    }
}

private struct ProjectRow: View {
    let project: ProjectRecord
    let isSelected: Bool
    let onSelect: () -> Void
    let onToggleSelection: () -> Void
    let onClean: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 9) {
            Button(action: onToggleSelection) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? BranchSpacePalette.purple : BranchSpacePalette.muted.opacity(0.55))
                    .frame(width: 23, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isSelected ? "Deselect \(project.branchName)" : "Select \(project.branchName)")
            .help(isSelected ? "Deselect this worktree" : "Select this worktree")

            Image(systemName: project.isGitWorktree ? "arrow.triangle.branch" : "folder")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(project.state == .dormant ? BranchSpacePalette.purple : BranchSpacePalette.blue)
                .frame(width: 28, height: 28)
                .background(.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(project.branchName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BranchSpacePalette.ink)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text(project.state.rawValue.capitalized)
                    Text("·")
                    Text(branchSpaceFormatBytes(project.reclaimableBytes))
                    Text("·")
                    Text(branchSpaceActivity(project.lastSourceActivity))
                }
                .font(.caption)
                .foregroundStyle(BranchSpacePalette.muted)
                .lineLimit(1)
            }

            Spacer(minLength: 5)

            ViewThatFits(in: .horizontal) {
                Button(action: onClean) {
                    Label("Clean", systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(BranchSpacePalette.purple)

                Button(action: onClean) {
                    Image(systemName: "sparkles")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(BranchSpacePalette.purple)
            }
            .accessibilityLabel("Review cleanup for \(project.branchName)")
            .help("Review cleanup for this worktree")

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(BranchSpacePalette.muted.opacity(isHovering ? 0.95 : 0.35))
                .offset(x: isHovering && !reduceMotion ? 2 : 0)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .background(
            isSelected ? BranchSpacePalette.purple.opacity(0.10) : .clear,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : BranchSpaceMotion.hover) {
                isHovering = hovering
            }
        }
    }
}

private struct WorktreesBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = false

    var body: some View {
        ZStack {
            Color(red: 0.985, green: 0.987, blue: 0.995)
            Circle()
                .fill(BranchSpacePalette.purple.opacity(0.08))
                .frame(width: 480, height: 480)
                .blur(radius: 120)
                .offset(x: phase ? 360 : 300, y: phase ? -230 : -180)
            Circle()
                .fill(BranchSpacePalette.teal.opacity(0.08))
                .frame(width: 400, height: 400)
                .blur(radius: 110)
                .offset(x: phase ? -330 : -280, y: phase ? 300 : 260)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 5.2).repeatForever(autoreverses: true), value: phase)
        .onAppear { phase = true }
        .allowsHitTesting(false)
    }
}
