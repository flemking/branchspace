import SwiftUI
import ProServices
import DeveloperData

/// "Free space now": everything BranchSpace found that would give disk space back, ranked, with one button to run the
/// safe parts. Folders go through the usual review, so nothing moves to the Trash without one.
struct ReliefSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            switch model.relief.phase {
            case .choosing: choosing
            case .running: running
            case .finished: finished
            }
        }
        .bsPage()
        .frame(width: 640)
        .frame(minHeight: 560, idealHeight: 720)
        .interactiveDismissDisabled(model.relief.isBusy)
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
                        Text("Looking for space to free…").font(BSType.body).foregroundStyle(.secondary)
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
                            Text("Still measuring — more may appear.").font(BSType.meta).foregroundStyle(.secondary)
                        }
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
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
                .disabled(selection.isEmpty)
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
                Text("Free space now").font(BSType.lexend(20, .semibold, relativeTo: .title2))
                if let storage = watcher.storage {
                    Text("\(branchSpaceFormatBytes(storage.availableBytes)) free of \(branchSpaceFormatBytes(storage.totalBytes))")
                        .font(BSType.body)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if let eta = watcher.burnRate?.timeUntilFull {
                    Label("At this rate the disk is full in \(DiskAlerts.duration(eta)).", systemImage: "hourglass")
                        .font(BSType.meta)
                        .foregroundStyle(BSColor.danger)
                }
            }
            Spacer()
        }
        .padding(BSSpacing.l)
    }

    // MARK: Running

    private var running: some View {
        let relief = model.relief
        let current = relief.rows.firstIndex { $0.status == .running } ?? relief.rows.count - 1
        let done = relief.rows.filter { $0.status != .waiting && $0.status != .running }.count
        return VStack(spacing: 0) {
            VStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.08), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: relief.rows.isEmpty ? 0 : CGFloat(done) / CGFloat(relief.rows.count))
                        .stroke(BSColor.accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(BSMotion.smooth, value: done)
                    VStack(spacing: 0) {
                        Text(branchSpaceFormatBytes(relief.freedBytes)).font(BSType.stat).monospacedDigit()
                        Text("freed so far").font(BSType.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 120, height: 120)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Clean Up progress: \(done) of \(relief.rows.count) steps done, \(branchSpaceFormatBytes(relief.freedBytes)) freed so far")
                Text("Cleaning up…").font(BSType.lexend(20, .semibold, relativeTo: .title2))
                Text("Step \(current + 1) of \(relief.rows.count). You can keep working — BranchSpace skips anything that's in use and tells you why.")
                    .font(BSType.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)
                    .monospacedDigit()
            }
            .padding(.horizontal, BSSpacing.xxl)
            .padding(.top, BSSpacing.xxl)
            .padding(.bottom, BSSpacing.xl)

            ScrollView {
                BSList {
                    ForEach(relief.rows) { StepRow(row: $0) }
                    if let opensLast = relief.opensLast { OpensLastRow(title: opensLast, note: "Opens last") }
                }
                .padding(.horizontal, BSSpacing.xl)
                .padding(.bottom, BSSpacing.m)
            }
            footer {
                Text("Every step keeps a receipt in Activity. Folders go to the Trash with Put Back.")
                    .font(BSType.meta)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done") {}.disabled(true)
            }
        }
    }

    // MARK: Done

    private var finished: some View {
        let relief = model.relief
        let worked = relief.rows.filter { $0.status.worked }
        let shown = worked.filter { Self.bytes($0.status) > 0 }
        let problems = relief.rows.filter { !$0.status.worked && $0.status != .waiting }
        let freed = relief.freedBytes
        let headline = freed > 0 ? "\(branchSpaceFormatBytes(freed)) freed"
            : relief.movedBytes > 0 ? "\(branchSpaceFormatBytes(relief.movedBytes)) moved to the Trash" : "Nothing was freed"
        let took = relief.duration.map { "took \(CleanUpSummary.duration($0))" }
        let subtitle = [model.volumeStorage.map { "\(branchSpaceFormatBytes($0.availableBytes)) free now" }, took].compactMap { $0 }.joined(separator: " · ")
        let tint = freed > 0 || relief.movedBytes > 0 ? BSKindColor.free : Color.secondary

        return VStack(spacing: 0) {
            HStack(spacing: 18) {
                Circle()
                    .fill(tint.opacity(0.18))
                    .frame(width: 64, height: 64)
                    .overlay {
                        Image(systemName: freed > 0 || relief.movedBytes > 0 ? "checkmark" : "minus")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(headline).font(BSType.lexend(28, .bold, relativeTo: .largeTitle)).monospacedDigit()
                    if !subtitle.isEmpty {
                        Text(subtitle).font(BSType.body).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 28)
            .padding(.top, 28)
            .padding(.bottom, 18)

            if let before = relief.availableBefore, let storage = model.volumeStorage, storage.totalBytes > 0 {
                BeforeAfter(total: storage.totalBytes, before: before, after: storage.availableBytes, freed: freed)
                    .padding(.horizontal, BSSpacing.xl)
            }

            if relief.movedBytes > 0 {
                HStack(spacing: BSSpacing.m) {
                    IconTile(symbol: "trash", color: BSColor.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(branchSpaceFormatBytes(relief.movedBytes)) is waiting in the Trash").font(BSType.bodyMedium).monospacedDigit()
                        Text("Your disk gets it back once it's deleted. Only what BranchSpace moved goes; Put Back stops working for it.")
                            .font(BSType.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: BSSpacing.s)
                    Button(model.isEmptyingTrash ? "Deleting…" : "Delete from Trash") {
                        Task { @MainActor in
                            if let outcome = await model.deleteBranchSpaceTrash() { model.relief.trashEmptied(freedBytes: outcome.freedBytes) }
                        }
                    }
                    .disabled(model.isEmptyingTrash || relief.isBusy)
                }
                .bsCard(radius: BSRadiusV2.list, padding: 14)
                .padding(.horizontal, BSSpacing.xl)
                .padding(.top, BSSpacing.m)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: BSSpacing.s) {
                    BSList {
                        ForEach(shown) { row in
                            ExpandableRow(
                                title: row.title,
                                subtitle: row.leftBehind.map { "Part of it stayed — \($0)" } ?? row.how,
                                value: branchSpaceFormatBytes(Self.bytes(row.status)),
                                color: row.category.map(BSKindColor.color(for:)) ?? BSKindColor.apps,
                                symbol: row.category?.symbol ?? (row.status.isMoved ? "trash" : "checkmark")
                            ) {
                                CoveredItems(row: row)
                            }
                        }
                        ForEach(problems) { ProblemRow(row: $0) }
                        if let opensLast = relief.opensLast { OpensLastRow(title: opensLast, note: "Opens when you close this") }
                    }
                    if worked.count > shown.count {
                        let count = worked.count - shown.count
                        Text("\(count) other step\(count == 1 ? "" : "s") had nothing to free.")
                            .font(BSType.meta)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                    }
                    StillHere(excluding: Set(problems.map(\.id)))
                }
                .padding(.horizontal, BSSpacing.xl)
                .padding(.vertical, 14)
            }

            VStack(alignment: .leading, spacing: BSSpacing.s) {
                if let note = CleanUpSummary.note(relief.rows.map(\.status)) { Text(note) }
                if worked.contains(where: { $0.category == .containers }) {
                    Text("OrbStack and Docker hand freed space back to macOS over a few moments.")
                }
            }
            .font(BSType.meta)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.bottom, BSSpacing.m)

            footer {
                if let receiptID = relief.receiptID {
                    Button("Receipt saved in Activity") {
                        model.relief.dismiss()
                        model.selection = .activity
                        model.activitySelection = receiptID
                    }
                    .buttonStyle(.link)
                    .font(BSType.meta.weight(.medium))
                    .disabled(relief.isBusy)
                }
                Spacer()
                if model.isPro && !model.settings.autoPrunes {
                    Button("Turn on Autopilot") { model.settings.autoPrunes = true }
                        .help("Prune caches by themselves when the disk gets low")
                }
                Button("Done") { model.relief.dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(relief.isBusy)
            }
        }
    }

    static func bytes(_ status: ReliefController.Status) -> UInt64 {
        switch status {
        case .done(let bytes), .moved(let bytes): bytes
        default: 0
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
                Text(suggestion.title).font(BSType.title)
                Text(suggestion.detail)
                    .font(BSType.meta)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: BSSpacing.s) {
                    Label(suggestion.isPermanent ? "Permanent" : "Goes to the Trash first", systemImage: suggestion.isPermanent ? "arrow.down.circle" : "trash")
                        .font(BSType.caption)
                        .foregroundStyle(.secondary)
                    if let caution = suggestion.caution {
                        Label(caution, systemImage: "exclamationmark.triangle")
                            .font(BSType.caption)
                            .foregroundStyle(BSColor.warning)
                    }
                }
            }
            Spacer(minLength: BSSpacing.m)
            VStack(alignment: .trailing, spacing: BSSpacing.xs) {
                Text((suggestion.isUpperBound ? "up to " : "") + branchSpaceFormatBytes(suggestion.bytes))
                    .font(BSType.title)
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

// MARK: - Clean Up steps

/// A step's mark: hollow while it waits, a spinner while it runs, green once it worked, orange when it didn't.
private struct StepMark: View {
    let status: ReliefController.Status

    var body: some View {
        Group {
            switch status {
            case .waiting: Circle().strokeBorder(.tertiary, lineWidth: 1.5)
            case .running: ProgressView().controlSize(.small)
            case .done, .moved: badge("checkmark", BSKindColor.free)
            case .skipped, .failed: badge("exclamationmark", BSKindColor.warning)
            }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }

    private func badge(_ symbol: String, _ color: Color) -> some View {
        Circle().fill(color).overlay {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
        }
    }
}

/// "Skipped — Codex is open. Quit it and run again."
private func problemLine(_ status: ReliefController.Status) -> String? {
    switch status {
    case .skipped(let reason): "Skipped — \(reason)"
    case .failed(let reason): "Didn't finish — \(reason)"
    default: nil
    }
}

/// One step while Clean Up runs.
private struct StepRow: View {
    let row: ReliefController.Row

    var body: some View {
        HStack(spacing: BSSpacing.m) {
            StepMark(status: row.status)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title)
                    .font(row.status == .running ? BSType.bodyMedium.weight(.semibold) : BSType.body)
                    .foregroundStyle(row.status == .waiting ? .secondary : .primary)
                if let line = problemLine(row.status) {
                    Text(line).font(BSType.meta).foregroundStyle(BSKindColor.warning).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: BSSpacing.m)
            trailing.font(BSType.body).monospacedDigit().lineLimit(1)
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var trailing: some View {
        switch row.status {
        case .done(let bytes): Text("Freed \(branchSpaceFormatBytes(bytes))").foregroundStyle(.secondary)
        case .moved(let bytes): Text("Moved \(branchSpaceFormatBytes(bytes)) to the Trash").foregroundStyle(.secondary)
        case .running: Text(row.doing ?? "Working…").foregroundStyle(BSColor.accent).truncationMode(.middle)
        case .skipped, .failed: Text("—").foregroundStyle(.secondary).accessibilityHidden(true)
        case .waiting: EmptyView()
        }
    }
}

/// The idle projects' review, which opens once the sheet closes.
private struct OpensLastRow: View {
    let title: String
    let note: String

    var body: some View {
        HStack(spacing: BSSpacing.m) {
            StepMark(status: .waiting)
            Text(title).font(BSType.body).foregroundStyle(.secondary)
            Spacer(minLength: BSSpacing.m)
            Text(note).font(BSType.body).foregroundStyle(.tertiary)
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }
}

/// A step that was skipped or failed, with its reason and a way to run only that step again.
private struct ProblemRow: View {
    @Environment(AppModel.self) private var model
    let row: ReliefController.Row

    /// The app in the way, when it's one BranchSpace can ask to quit.
    private var quits: (id: String, name: String)? {
        guard row.id.hasPrefix("devdata-"), case .skipped = row.status else { return nil }
        let id = String(row.id.dropFirst("devdata-".count))
        return model.mac.inUse[id].flatMap { $0.canQuit ? (id, $0.name) : nil }
    }

    private var title: String {
        if row.status == .running { return "Running…" }
        return quits.map { "Quit \($0.name) & Clean" } ?? "Run Again"
    }

    var body: some View {
        HStack(spacing: BSSpacing.m) {
            StepMark(status: row.status)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).font(BSType.bodyMedium)
                if let line = problemLine(row.status) {
                    Text(line).font(BSType.meta).foregroundStyle(BSKindColor.warning).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: BSSpacing.m)
            Button(title) {
                if let quits { model.quitAndClean(targetID: quits.id) } else { model.rerunCleanUpStep(row.id) }
            }
                .controlSize(.small)
                .disabled(model.relief.isBusy)
                .accessibilityLabel("\(title): \(row.title)")
        }
        .frame(minHeight: 52)
    }
}

/// What Clean Up found but left, each with why and what you can do about it.
private struct StillHere: View {
    @Environment(AppModel.self) private var model
    let excluding: Set<String>

    var body: some View {
        // Projects open their own review, and the Trash has its banner.
        let items = model.macPlan.items(in: .safe).filter { item in
            guard case .cleanDeveloperData = item.action else { return false }
            return !excluding.contains(item.id) && (item.blocked != nil || item.isUpperBound)
        }
        if !items.isEmpty {
            Text("Still here, and why").font(BSType.title).padding(.top, BSSpacing.m).padding(.horizontal, 14)
            BSList { ForEach(items) { row($0) } }
        }
    }

    private func row(_ item: MacPlanItem) -> some View {
        HStack(spacing: BSSpacing.m) {
            IconTile(symbol: item.symbol, color: MacColor.color(for: item), size: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(BSType.bodyMedium)
                Text(item.blocked.map { "\($0.reason). Clearing its files now could break it." }
                     ?? "Its own cleanup kept what your projects may still need.")
                    .font(BSType.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: BSSpacing.m)
            Text(branchSpaceFormatBytes(item.bytes)).font(BSType.body).foregroundStyle(.secondary).monospacedDigit()
            if case .cleanDeveloperData(let id) = item.action {
                if let user = item.blocked {
                    if user.canQuit {
                        Button("Quit & Clean") { model.quitAndClean(targetID: id) }
                            .accessibilityLabel("Quit \(user.name) and clean \(item.title)")
                    }
                } else if DevDataCatalog.target(id: id)?.cleaning.commands(for: .everything) != nil {
                    Button("Clear It All…") { model.reviewEmptying(targetID: id) }
                        .help("Review emptying \(item.title). Projects download again what they need.")
                }
            }
        }
        .controlSize(.small)
        .disabled(model.relief.isBusy)
        .frame(minHeight: 52)
    }
}

/// What a finished step covered: its items, or how it ran when that's all it knows.
private struct CoveredItems: View {
    let row: ReliefController.Row

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if row.items.isEmpty {
                Text(row.how ?? row.title).lineLimit(2).truncationMode(.middle)
            } else {
                ForEach(Array(row.items.enumerated()), id: \.offset) { _, item in
                    HStack {
                        Text(item.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: BSSpacing.m)
                        if let bytes = item.bytes { Text(branchSpaceFormatBytes(bytes)).monospacedDigit() }
                    }
                }
            }
        }
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
    }
}

/// Free space before and after the run on two bars; the accent part of "After" is what Clean Up freed.
private struct BeforeAfter: View {
    let total: UInt64
    let before: UInt64
    let after: UInt64
    let freed: UInt64

    var body: some View {
        let used = Color(nsColor: .systemGray)
        let shownFreed = min(freed, after)
        VStack(alignment: .leading, spacing: 10) {
            bar("Before", free: before, color: .secondary, parts: [
                ChartPart(id: "used", label: "Used", value: Double(total - min(before, total)), color: used),
                ChartPart(id: "free", label: "Free", value: Double(before), color: BSKindColor.free)
            ])
            bar("After", free: after, color: BSKindColor.free, parts: [
                ChartPart(id: "used", label: "Used", value: Double(total - min(after, total)), color: used),
                ChartPart(id: "freed", label: "Freed by Clean Up", value: Double(shownFreed), color: BSColor.accent),
                ChartPart(id: "free", label: "Free", value: Double(after - shownFreed), color: BSKindColor.free)
            ])
            if shownFreed > 0 {
                Label { Text("Freed by Clean Up") } icon: { Circle().fill(BSColor.accent).frame(width: 7, height: 7) }
                    .font(BSType.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 56)
            }
        }
        .padding(.horizontal, BSSpacing.l)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: BSRadiusV2.list, style: .continuous).fill(.fill.quaternary))
    }

    private func bar(_ label: String, free: UInt64, color: Color, parts: [ChartPart]) -> some View {
        HStack(spacing: BSSpacing.m) {
            Text(label).font(BSType.meta).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
            ProportionBar(parts: parts, height: 14)
            Text(branchSpaceFormatBytes(free))
                .font(BSType.meta.weight(.semibold))
                .foregroundStyle(color)
                .monospacedDigit()
                .frame(width: 72, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(branchSpaceFormatBytes(total - min(free, total))) used, \(branchSpaceFormatBytes(free)) free")
    }
}
