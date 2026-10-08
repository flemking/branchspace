import SwiftUI
import ProServices

/// "Free space now": everything BranchSpace found that would give disk space back, ranked, with one button to run the
/// safe parts. Folders go through the usual review, so nothing moves to the Trash without one.
struct ReliefSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            switch model.relief.phase {
            case .choosing: choosing
            case .running, .finished: progress
            }
        }
        .frame(width: 620)
        .frame(minHeight: 500)
        .interactiveDismissDisabled(model.relief.phase == .running)
    }

    // MARK: Choosing

    private var choosing: some View {
        let suggestions = model.reliefSuggestions
        let selection = model.relief.selection(
            suggested: ReliefPlanner.defaultSelection(suggestions),
            available: Set(suggestions.filter(\.runsInBatch).map(\.id))
        )
        let bytes = ReliefPlanner.selectedBytes(suggestions, selection: selection)
        let isLooking = model.developerData.isScanning || model.docker.isLoading

        return VStack(spacing: 0) {
            header
            Divider()
            if suggestions.isEmpty {
                Spacer()
                if isLooking {
                    VStack(spacing: BSSpacing.m) {
                        ProgressView()
                        Text("Looking for space to free…").foregroundStyle(.secondary)
                    }
                } else {
                    BSEmptyState(
                        title: "Nothing big to free right now",
                        systemImage: "checkmark.circle",
                        detail: "BranchSpace found no cache, unused Docker image or idle project worth clearing."
                    )
                }
                Spacer()
            } else {
                List {
                    ForEach(suggestions) { suggestion in
                        SuggestionRow(suggestion: suggestion, isSelected: selection.contains(suggestion.id)) {
                            model.relief.toggle(suggestion.id, currentSelection: selection)
                        }
                        .listRowSeparator(.visible)
                    }
                    if isLooking {
                        HStack(spacing: BSSpacing.s) {
                            ProgressView().controlSize(.small)
                            Text("Still measuring — more may appear.").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                .listStyle(.inset)
            }
            footer {
                Button("Not Now") { model.relief.dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if !model.isPro && bytes > 0 { ProBadge() }
                Button(bytes > 0 ? "Free \(branchSpaceFormatBytes(bytes))" : "Free Space") {
                    model.freeSpaceNow(selection: selection)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(bytes == 0)
            }
        }
    }

    private var header: some View {
        let watcher = model.diskWatcher
        return HStack(alignment: .top, spacing: BSSpacing.m) {
            Image(systemName: watcher.level >= .critical ? "externaldrive.badge.exclamationmark" : "externaldrive")
                .font(.system(size: 30))
                .foregroundStyle(levelColor(watcher.level))
            VStack(alignment: .leading, spacing: BSSpacing.xs) {
                Text("Free space now").font(.title2.weight(.semibold)).bsRounded()
                if let storage = watcher.storage {
                    Text("\(branchSpaceFormatBytes(storage.availableBytes)) free of \(branchSpaceFormatBytes(storage.totalBytes))")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if let eta = watcher.burnRate?.timeUntilFull {
                    Label("At this rate the disk is full in \(DiskAlerts.duration(eta)).", systemImage: "hourglass")
                        .font(.callout)
                        .foregroundStyle(BSColor.danger)
                }
            }
            Spacer()
        }
        .padding(BSSpacing.l)
    }

    // MARK: Running and finished

    private var progress: some View {
        let relief = model.relief
        return VStack(spacing: 0) {
            VStack(spacing: BSSpacing.s) {
                if relief.phase == .running {
                    ProgressView().controlSize(.large)
                    Text("Freeing space…").font(.title3.weight(.semibold))
                } else {
                    Image(systemName: relief.freedBytes > 0 ? "checkmark.circle.fill" : "minus.circle")
                        .font(.system(size: 44))
                        .foregroundStyle(relief.freedBytes > 0 ? BSColor.active : Color.secondary)
                    Text(relief.freedBytes > 0 ? "Freed \(branchSpaceFormatBytes(relief.freedBytes))" : "Nothing was freed")
                        .font(.title.weight(.semibold))
                        .bsRounded()
                        .monospacedDigit()
                    if let storage = model.diskWatcher.storage {
                        Text("\(branchSpaceFormatBytes(storage.availableBytes)) free now")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
            .padding(BSSpacing.xl)
            .frame(maxWidth: .infinity)

            List(relief.rows) { row in
                HStack(spacing: BSSpacing.s) {
                    statusIcon(row.status)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title)
                        if let note = note(for: row.status) {
                            Text(note).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if case .done(let bytes) = row.status {
                        Text(branchSpaceFormatBytes(bytes)).monospacedDigit().foregroundStyle(.secondary)
                    } else if case .moved(let bytes) = row.status {
                        Text("\(branchSpaceFormatBytes(bytes)) moved").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.inset)

            if relief.phase == .finished, relief.movedBytes > 0 {
                HStack(spacing: BSSpacing.s) {
                    Text("\(branchSpaceFormatBytes(relief.movedBytes)) is in the Trash and comes back once it's deleted from there.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Delete from Trash") {
                        Task { @MainActor in
                            if let outcome = await model.deleteBranchSpaceTrash() { model.relief.trashEmptied(freedBytes: outcome.freedBytes) }
                        }
                    }
                    .disabled(model.isEmptyingTrash)
                }
                .padding(.horizontal, BSSpacing.l)
                .padding(.bottom, BSSpacing.s)
            }
            if relief.phase == .finished {
                Text("OrbStack and Docker hand freed space back to macOS over a few moments.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, BSSpacing.s)
            }
            footer {
                Spacer()
                Button("Done") { model.relief.dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(relief.phase == .running)
            }
        }
    }

    @ViewBuilder
    private func statusIcon(_ status: ReliefController.Status) -> some View {
        switch status {
        case .waiting: Image(systemName: "circle").foregroundStyle(.tertiary)
        case .running: ProgressView().controlSize(.small)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(BSColor.active)
        case .moved: Image(systemName: "trash.circle.fill").foregroundStyle(BSColor.active)
        case .skipped: Image(systemName: "pause.circle.fill").foregroundStyle(BSColor.warning)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(BSColor.danger)
        }
    }

    private func note(for status: ReliefController.Status) -> String? {
        switch status {
        case .moved: "In the Trash, with Put Back. The space comes back once it's deleted from the Trash."
        case .skipped(let reason): "Left alone: \(reason)"
        case .failed(let reason): reason
        default: nil
        }
    }

    private func levelColor(_ level: DiskLevel) -> Color {
        switch level {
        case .ok, .low: BSColor.warning
        case .critical, .emergency: BSColor.danger
        }
    }

    private func footer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: BSSpacing.s) { content() }
            .controlSize(.large)
            .padding(BSSpacing.l)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
    }
}

/// One suggestion: what it is, why it's safe, what it could give back, and how to act on it.
private struct SuggestionRow: View {
    @Environment(AppModel.self) private var model
    let suggestion: ReliefSuggestion
    let isSelected: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: BSSpacing.m) {
            leading
            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                Text(suggestion.title).font(.headline)
                Text(suggestion.detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: BSSpacing.s) {
                    Label(suggestion.isPermanent ? "Permanent" : "Goes to the Trash first", systemImage: suggestion.isPermanent ? "arrow.down.circle" : "trash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let caution = suggestion.caution {
                        Label(caution, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(BSColor.warning)
                    }
                }
            }
            Spacer(minLength: BSSpacing.m)
            VStack(alignment: .trailing, spacing: BSSpacing.xs) {
                Text((suggestion.isUpperBound ? "up to " : "") + branchSpaceFormatBytes(suggestion.bytes))
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(suggestion.runsInBatch || suggestion.needsReview ? BSColor.accent : Color.secondary)
                trailingAction
            }
        }
        .padding(.vertical, BSSpacing.xs)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var leading: some View {
        if suggestion.runsInBatch {
            Toggle("", isOn: Binding(get: { isSelected }, set: { _ in toggle() }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .accessibilityLabel(suggestion.title)
        } else {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 16)
        }
    }

    @ViewBuilder
    private var trailingAction: some View {
        switch suggestion.kind {
        case .folders(let ids):
            Button("Review…") { model.reviewReliefFolders(projectIDs: ids) }
                .controlSize(.small)
        case .openTarget(let id):
            Button("Show") { model.openDeveloperData(target: id) }
                .controlSize(.small)
        case .prune, .dockerBuildCache, .dockerImages, .emptyTrash, .restart, .trash, .simulatorRuntimes:
            EmptyView()
        }
    }

    private var icon: String {
        switch suggestion.kind {
        case .folders: "folder"
        case .restart: "restart"
        default: "questionmark.folder"
        }
    }
}
