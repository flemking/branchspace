import AppKit
import SwiftUI
import BranchSpaceModels

/// Every cleanup BranchSpace ran, by day, with the way back for each: Put Back while the folders are still in the
/// Trash, and the command that reinstalls dependencies.
struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var filter: ActivityFilter = .all
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        @Bindable var model = model
        let sections = ReceiptPresentation.sections(
            model.receipts,
            filter: filter,
            query: query,
            projects: model.presenter.snapshot.projectsByID
        )

        List(selection: $model.activitySelection) {
            ForEach(sections) { section in
                Section {
                    ForEach(section.receipts) { receipt in
                        ReceiptRow(receipt: receipt, title: receipt.title(project: model.presenter.snapshot.projectsByID[receipt.projectID]))
                            .tag(Optional(receipt.id))
                            .contextMenu { ReceiptActions(receipt: receipt) }
                    }
                } header: {
                    HStack {
                        Text(section.title)
                        Spacer()
                        Text(branchSpaceFormatBytes(ReceiptPresentation.recoveredBytes(section.receipts))).monospacedDigit()
                    }
                }
            }
        }
        .listStyle(.inset)
        .overlay {
            if sections.isEmpty {
                emptyState
            }
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Repositories, branches, paths")
        .searchFocused($isSearchFocused)
        .onChange(of: isSearchFocused) { _, focused in model.isSearchFieldFocused = focused }
        .onChange(of: model.searchFocusRequest) { isSearchFocused = true }
        .onDisappear { model.isSearchFieldFocused = false }
        .toolbar {
            ToolbarItem {
                Menu {
                    Picker("Show", selection: $filter) {
                        ForEach(ActivityFilter.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Filter", systemImage: filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                }
                .help(filter == .all ? "Filter activity" : "Showing \(filter.title.lowercased())")
            }
            ToolbarSpacer(.fixed)
            ToolbarItem {
                Button {
                    model.isInspectorPresented.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.trailing")
                }
                .disabled(model.activitySelection == nil)
                .help(model.isInspectorPresented ? "Hide the inspector (⌥⌘I)" : "Show the inspector (⌥⌘I)")
            }
        }
        .inspector(isPresented: model.inspectorBinding(hasSelection: model.activitySelection != nil)) {
            ReceiptInspector()
                .inspectorColumnWidth(min: 270, ideal: 310, max: 400)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.receipts.isEmpty {
            BSEmptyState(
                title: "No cleanups yet",
                systemImage: "clock.arrow.circlepath",
                detail: "Every reviewed cleanup is recorded here, with a way to put it back.",
                actionTitle: "Open My Mac",
                action: { model.selection = .myMac }
            )
        } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            BSEmptyState(
                title: "Nothing in \(filter.title)",
                systemImage: "line.3.horizontal.decrease.circle",
                actionTitle: "Show All Activity",
                action: { filter = .all }
            )
        }
    }
}

// MARK: - Row

private struct ReceiptRow: View {
    let receipt: CleanupReceipt
    let title: String

    var body: some View {
        HStack(spacing: BSSpacing.m) {
            Image(systemName: receipt.status.symbol)
                .font(.title3)
                .foregroundStyle(receipt.status.tint)
                .frame(width: 24)
                .accessibilityLabel(receipt.status.displayName)
            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: BSSpacing.m)
            Text(receipt.createdAt.formatted(date: .omitted, time: .shortened))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, BSSpacing.xxs)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        if receipt.isCleanUpSummary {
            let skipped = receipt.results.filter { if case .removed = $0.outcome { false } else { true } }.count
            let size = receipt.status == .planned ? "Didn't finish" : "Cleaned \(branchSpaceFormatBytes(receipt.estimatedBytes))"
            return skipped == 0 ? size : "\(size) · \(skipped) not cleaned"
        }
        let folders = "\(receipt.paths.count) folder\(receipt.paths.count == 1 ? "" : "s")"
        switch receipt.status {
        case .reverted: return "Put back · \(folders)"
        case .emptied: return "Freed \(branchSpaceFormatBytes(receipt.estimatedBytes)) · \(folders)"
        case .completed:
            // Moved isn't freed: the Trash has to be emptied first.
            return receipt.canPutBack ? "\(branchSpaceFormatBytes(receipt.estimatedBytes)) to the Trash · \(folders)"
                : "Freed \(branchSpaceFormatBytes(receipt.estimatedBytes))"
        default: return "\(receipt.status.displayName) · \(branchSpaceFormatBytes(receipt.estimatedBytes)) · \(folders)"
        }
    }
}

extension CleanupStatus {
    var symbol: String {
        switch self {
        case .completed: return "checkmark.circle.fill"
        case .reverted: return "arrow.uturn.backward.circle.fill"
        case .emptied: return "checkmark.seal.fill"
        case .partial, .failed: return "exclamationmark.triangle.fill"
        case .planned, .canceled: return "circle.dashed"
        }
    }

    var tint: Color {
        switch self {
        case .completed: return BSColor.active
        case .reverted: return BSColor.recent
        case .emptied: return BSColor.active
        case .partial, .failed: return BSColor.warning
        case .planned, .canceled: return BSColor.protected
        }
    }
}

/// Put Back, Show in Trash and Open Project Folder, for the row context menu.
private struct ReceiptActions: View {
    @Environment(AppModel.self) private var model
    let receipt: CleanupReceipt

    var body: some View {
        if receipt.canPutBack {
            Button("Put Back") { model.putBack([receipt]) }
                .disabled(model.isPuttingBack || model.isExecutingCleanup)
            Button("Show in Trash") { model.showInTrash([receipt]) }
        }
        if let command = receipt.wakeCommand {
            Button("Copy Reinstall Command") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
            }
            if let project = model.presenter.snapshot.projectsByID[receipt.projectID], receipt.status != .reverted {
                Button(model.isPro ? "Wake…" : "Wake… (Pro)") { model.wake(project) }
            }
        }
        if let project = model.presenter.snapshot.projectsByID[receipt.projectID] {
            Divider()
            Button("Open Project Folder") { model.openProject(project) }
        }
    }
}

// MARK: - Inspector

private struct ReceiptInspector: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let id = model.activitySelection, let receipt = model.receipts.first(where: { $0.id == id }) {
            ReceiptDetail(receipt: receipt, project: model.presenter.snapshot.projectsByID[receipt.projectID])
                .id(id)
        } else {
            ContentUnavailableView(
                "No Selection",
                systemImage: "sidebar.trailing",
                description: Text("Select a cleanup to see what moved and how to put it back.")
            )
        }
    }
}

private struct ReceiptDetail: View {
    @Environment(AppModel.self) private var model
    let receipt: CleanupReceipt
    let project: ProjectRecord?

    private var notCleaned: [(name: String, reason: String)] {
        receipt.results.compactMap { result in
            switch result.outcome {
            case .skipped(let reason): return (name(result.path), reason)
            case .failed(let message): return (name(result.path), message)
            case .trashed, .removed: return nil
            }
        }
    }

    /// A folder's name, or a Clean Up step's title as it is.
    private func name(_ path: String) -> String {
        receipt.isCleanUpSummary ? path : URL(fileURLWithPath: path).lastPathComponent
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: BSSpacing.s) {
                    Text(receipt.title(project: project))
                        .font(.title3.weight(.semibold))
                        .bsRounded()
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Text(receipt.createdAt.formatted(date: .complete, time: .shortened))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(spacing: BSSpacing.s) {
                        StatusBadge(safety: SafetyBadge(title: receipt.status.displayName, tint: receipt.status.tint, systemImage: receipt.status.symbol, detail: receipt.status.displayName))
                        SizeLabel(bytes: receipt.estimatedBytes)
                            .font(.subheadline.weight(.medium))
                    }
                }
                .padding(.vertical, BSSpacing.xs)
            }

            if receipt.isCleanUpSummary {
                Section("Cleaned") {
                    ForEach(Array(receipt.results.enumerated()), id: \.offset) { _, result in
                        if case .removed = result.outcome { Text(result.path).font(.callout) }
                    }
                    Text("Cache, Docker and Developer Data steps also keep their own receipts here. What went to the Trash can be put back from there.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Section(receipt.status == .reverted ? "Put back" : receipt.status == .emptied ? "Removed from the Trash" : "Moved to the Trash") {
                    if receipt.paths.isEmpty {
                        Text("No folders were moved.").foregroundStyle(.secondary)
                    } else {
                        ForEach(receipt.paths, id: \.self) { path in
                            Text(branchSpaceCompactPath(URL(fileURLWithPath: path)))
                                .font(.callout.monospaced())
                                .lineLimit(2)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                        }
                    }
                }
            }

            if !notCleaned.isEmpty {
                Section("Not cleaned") {
                    ForEach(Array(notCleaned.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                            Text(item.name).font(.callout.monospaced())
                            Text(item.reason).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if !receipt.isCleanUpSummary {
                Section("Restore") {
                    if receipt.canPutBack {
                        VStack(alignment: .leading, spacing: BSSpacing.s) {
                            Text("The folders are still in the Trash, so they can go back exactly where they were.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack {
                                Button("Put Back") { model.putBack([receipt]) }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(model.isPuttingBack || model.isExecutingCleanup)
                                Button("Show in Trash") { model.showInTrash([receipt]) }
                            }
                        }
                    } else if receipt.status == .reverted {
                        Label("These folders are back where they were.", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    if let command = receipt.wakeCommand {
                        VStack(alignment: .leading, spacing: BSSpacing.s) {
                            Text("Or reinstall dependencies from the lockfile. Scripts stay disabled until you review the command.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            CommandField(command: command) { model.copyWakeCommand(for: receipt) }
                            if let project, receipt.status != .reverted {
                                WakeButton(project: project)
                            }
                        }
                    }
                    if let project {
                        Button("Open Project Folder") { model.openProject(project) }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
