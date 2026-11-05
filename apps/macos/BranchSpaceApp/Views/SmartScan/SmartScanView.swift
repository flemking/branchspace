import AppKit
import SwiftUI

/// The home screen. One button scans projects, caches, Docker and the Trash together; one more cleans what's checked.
struct SmartScanView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let phase = model.smartScan.phase
        ZStack {
            HeroBackdrop()
            Group {
                switch phase {
                case .idle: SmartScanStart()
                case .scanning: SmartScanScanning()
                case .results: SmartScanResults()
                case .cleaning: SmartScanCleaning()
                case .done: SmartScanDone()
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
        }
        .bsAnimation(BSMotion.smooth, value: phase)
    }
}

// MARK: - Start

private struct SmartScanStart: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: BSSpacing.xl) {
            Spacer(minLength: BSSpacing.xl)
            HeroEmblem(symbol: "sparkles", isBusy: model.smartScan.isQuietScanning)
            HeroTitle(title: "Smart Scan", subtitle: "Build junk, caches and Docker leftovers — found and cleaned in one go.")
            ScopeMenu()
            Spacer(minLength: BSSpacing.xl)
            BigRoundButton(title: "Scan") { model.runSmartScan() }
                .accessibilityIdentifier("smart-scan-start")
            Spacer().frame(height: BSSpacing.l)
        }
        .padding(BSSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// What Smart Scan looks at, as one glass chip with a menu: the project folders, plus caches and Docker.
private struct ScopeMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            if model.locations.isEmpty {
                Text("No project folder yet")
            } else {
                Section("Project folders") {
                    ForEach(model.locations, id: \.self) { url in
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        } label: {
                            Label(branchSpaceCompactPath(url), systemImage: model.lockedLocations.contains(url) ? "lock" : "folder")
                        }
                    }
                }
            }
            Button("Add Project Folder…") { model.chooseAdditionalLocations() }
            Divider()
            Text("Also checks developer caches, Docker and the Trash")
        } label: {
            HStack(spacing: BSSpacing.s) {
                Image(systemName: "folder.fill").foregroundStyle(BSColor.accent)
                Text(summary).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .font(.callout.weight(.medium))
            .padding(.horizontal, BSSpacing.l)
            .padding(.vertical, BSSpacing.s + 2)
            .glassEffect(.regular, in: .capsule)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("What Smart Scan looks at")
    }

    private var summary: String {
        let locations = model.locations
        switch locations.count {
        case 0: return "Caches and Docker"
        case 1: return "\(locations[0].lastPathComponent) + caches and Docker"
        default: return "\(locations.count) folders + caches and Docker"
        }
    }
}

// MARK: - Scanning

private struct SmartScanScanning: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let found = model.smartScanLiveBytes
        VStack(spacing: BSSpacing.xl) {
            Spacer(minLength: BSSpacing.xl)
            HeroEmblem(symbol: "sparkles", isBusy: true)
            VStack(spacing: BSSpacing.xs) {
                Text(branchSpaceFormatBytes(found))
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(found)))
                    .bsAnimation(BSMotion.stream, value: found)
                Text("found so far")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: BSSpacing.s) {
                StepChip(title: "Projects", symbol: "shippingbox", state: projectState)
                StepChip(title: "Caches", symbol: "hammer", state: model.developerData.isScanning ? .running : .done)
                StepChip(title: "Docker", symbol: "cube", state: dockerState)
            }
            Spacer(minLength: BSSpacing.xl)
            BigRoundButton(title: "Stop", isProminent: false) { model.cancelSmartScan() }
            Spacer().frame(height: BSSpacing.l)
        }
        .padding(BSSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var projectState: StepChip.State {
        if model.root == nil { return .skipped }
        return model.isScanning ? .running : .done
    }

    private var dockerState: StepChip.State {
        if model.docker.isLoading { return .running }
        return model.docker.isAvailable == false ? .skipped : .done
    }
}

private struct StepChip: View {
    enum State { case running, done, skipped }
    let title: String
    let symbol: String
    let state: State

    var body: some View {
        HStack(spacing: BSSpacing.xs + 2) {
            switch state {
            case .running: ProgressView().controlSize(.small)
            case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(BSColor.active)
            case .skipped: Image(systemName: "minus.circle").foregroundStyle(.tertiary)
            }
            Text(title)
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(state == .skipped ? .secondary : .primary)
        .padding(.horizontal, BSSpacing.m)
        .padding(.vertical, BSSpacing.xs + 2)
        .glassEffect(.regular, in: .capsule)
        .bsAnimation(BSMotion.snappy, value: state)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(state == .running ? "scanning" : state == .done ? "done" : "skipped")")
    }
}

// MARK: - Results

private struct SmartScanResults: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let groups = model.smartScanGroups
        let total = groups.reduce(UInt64(0)) { $0 + $1.bytes }
        let selected = model.smartSelectedBytes
        VStack(spacing: BSSpacing.xl) {
            Spacer(minLength: BSSpacing.l)
            if groups.isEmpty {
                HeroEmblem(symbol: "checkmark", tint: BSColor.active)
                HeroTitle(title: "All clean", subtitle: "Nothing worth cleaning right now. BranchSpace keeps an eye on it for you.")
            } else {
                VStack(spacing: BSSpacing.xs) {
                    Text(branchSpaceFormatBytes(total))
                        .font(.system(size: 60, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(total)))
                        .foregroundStyle(BSColor.accent)
                    Text("ready to clean")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                let columns = min(groups.count + (model.root == nil ? 1 : 0), 4)
                GlassEffectContainer(spacing: BSSpacing.l) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 170, maximum: 240), spacing: BSSpacing.l), count: max(columns, 1)), spacing: BSSpacing.l) {
                        ForEach(groups) { group in
                            GroupTile(group: group)
                        }
                        if model.root == nil {
                            AddProjectsTile()
                        }
                    }
                }
                .frame(maxWidth: CGFloat(max(columns, 1)) * 256)
            }
            if groups.isEmpty, model.root == nil {
                AddProjectsTile().frame(width: 240)
            }
            Spacer(minLength: BSSpacing.l)
            if groups.isEmpty {
                BigRoundButton(title: "Rescan") { model.runSmartScan() }
            } else {
                VStack(spacing: BSSpacing.xs) {
                    BigRoundButton(title: "Clean", isEnabled: selected > 0) { model.smartClean() }
                        .accessibilityIdentifier("smart-scan-clean")
                        .accessibilityLabel(selected > 0 ? "Clean \(branchSpaceFormatBytes(selected))" : "Clean")
                    HStack(spacing: BSSpacing.s) {
                        Text(selected > 0 ? "\(branchSpaceFormatBytes(selected)) selected" : "Nothing selected")
                            .monospacedDigit()
                        Text("·")
                        Button("Scan Again") { model.runSmartScan() }
                            .buttonStyle(.link)
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
            }
            Spacer().frame(height: BSSpacing.s)
        }
        .padding(BSSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .bsAnimation(BSMotion.hero, value: total)
    }
}

/// One kind of junk: what it is, how big, checked or not, and a way to look closer.
private struct GroupTile: View {
    @Environment(AppModel.self) private var model
    let group: SmartScanGroup
    @State private var isHovering = false

    var body: some View {
        let kind = group.kind
        let isUnlocked = model.isUnlocked(kind)
        let isChecked = model.isSmartChecked(kind)
        VStack(alignment: .leading, spacing: BSSpacing.s) {
            HStack(alignment: .top) {
                Image(systemName: kind.symbol)
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(tint.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Spacer()
                if isUnlocked {
                    Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(isChecked ? AnyShapeStyle(BSColor.accent) : AnyShapeStyle(.tertiary))
                        .contentTransition(.symbolEffect(.replace))
                } else {
                    ProBadge()
                }
            }
            Spacer(minLength: BSSpacing.xs)
            Text(kind.title)
                .font(.headline)
            Text((group.isUpperBound ? "up to " : "") + branchSpaceFormatBytes(group.bytes))
                .font(.title2.weight(.semibold))
                .bsRounded()
                .monospacedDigit()
                .foregroundStyle(isChecked ? AnyShapeStyle(BSColor.accent) : AnyShapeStyle(.primary))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
            Button("Review") { review() }
                .buttonStyle(.link)
                .font(.callout)
        }
        .padding(BSSpacing.l)
        .frame(height: 210)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(isChecked ? BSColor.accent.opacity(0.14) : .clear).interactive(), in: .rect(cornerRadius: BSRadius.hero))
        .overlay {
            RoundedRectangle(cornerRadius: BSRadius.hero, style: .continuous)
                .strokeBorder(isChecked ? BSColor.accent.opacity(0.6) : .clear, lineWidth: 1.5)
        }
        .contentShape(RoundedRectangle(cornerRadius: BSRadius.hero, style: .continuous))
        .onTapGesture { model.toggleSmartGroup(kind) }
        .onHover { isHovering = $0 }
        .bsAnimation(BSMotion.snappy, value: isChecked)
        .help(isUnlocked ? group.parts.joined(separator: ", ") : "Cleaning this in one click is part of BranchSpace Pro")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(kind.title), \(branchSpaceFormatBytes(group.bytes))\(isUnlocked ? (isChecked ? ", selected" : ", not selected") : ", requires Pro")")
    }

    private var tint: Color {
        switch group.kind {
        case .projects: BSColor.accent
        case .caches: BSColor.recent
        case .docker: BSColor.hibernated
        case .trash: BSColor.warning
        }
    }

    /// What's inside, in a few words: the biggest parts by name.
    private var detail: String {
        let names = group.parts.prefix(2).joined(separator: ", ")
        let more = group.parts.count > 2 ? " and \(group.parts.count - 2) more" : ""
        return names.isEmpty ? group.kind.caption : names + more
    }

    private func review() {
        switch group.kind {
        case .projects:
            model.worktreeFilter = .all
            model.worktreeSelection = Set(group.projectIDs)
            model.isInspectorPresented = true
            model.selection = .worktrees
        case .caches:
            model.selection = .developerData
        case .docker:
            model.selection = .docker
        case .trash:
            model.openTrash()
        }
    }
}

/// Shown when no project folder is set: one click to add one.
private struct AddProjectsTile: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.chooseAdditionalLocations()
        } label: {
            VStack(spacing: BSSpacing.s) {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 30))
                    .foregroundStyle(BSColor.accent)
                Text("Add your projects")
                    .font(.headline)
                Text("Find node_modules, build folders and more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(BSSpacing.l)
            .frame(maxWidth: .infinity)
            .frame(height: 210)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: BSRadius.hero))
        .overlay {
            RoundedRectangle(cornerRadius: BSRadius.hero, style: .continuous)
                .strokeBorder(BSColor.accent.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
        }
    }
}

// MARK: - Cleaning

private struct SmartScanCleaning: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let state = model.smartScan
        let finished = state.steps.filter { if case .waiting = $0.status { return false }; if case .running = $0.status { return false }; return true }.count
        let progress = state.steps.isEmpty ? nil : Double(finished) / Double(state.steps.count)
        VStack(spacing: BSSpacing.xl) {
            Spacer(minLength: BSSpacing.xl)
            HeroEmblem(symbol: "wand.and.sparkles", isBusy: true, progress: progress)
            VStack(spacing: BSSpacing.xs) {
                Text(state.isAwaitingProjectReview ? "Review the project folders" : "Cleaning…")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                Text("\(branchSpaceFormatBytes(state.cleanedBytes)) so far")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(state.cleanedBytes)))
            }
            VStack(alignment: .leading, spacing: BSSpacing.s) {
                ForEach(state.steps) { step in
                    HStack(spacing: BSSpacing.s) {
                        StepIcon(status: step.status)
                        Text(step.title).lineLimit(1)
                        Spacer(minLength: BSSpacing.m)
                        if case .done(let bytes) = step.status {
                            Text(branchSpaceFormatBytes(bytes)).monospacedDigit().foregroundStyle(.secondary)
                        } else if case .skipped(let reason) = step.status {
                            Text(reason).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        } else if case .failed(let reason) = step.status {
                            Text(reason).font(.caption).foregroundStyle(BSColor.danger).lineLimit(1)
                        }
                    }
                    .font(.callout)
                }
            }
            .padding(BSSpacing.l)
            .frame(maxWidth: 460)
            .glassEffect(.regular, in: .rect(cornerRadius: BSRadius.hero))
            .bsAnimation(BSMotion.snappy, value: state.steps)
            Spacer(minLength: BSSpacing.xl)
        }
        .padding(BSSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct StepIcon: View {
    let status: ReliefController.Status

    var body: some View {
        Group {
            switch status {
            case .waiting: Image(systemName: "circle").foregroundStyle(.tertiary)
            case .running: ProgressView().controlSize(.small)
            case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(BSColor.active)
            case .skipped: Image(systemName: "pause.circle.fill").foregroundStyle(BSColor.warning)
            case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(BSColor.danger)
            }
        }
        .frame(width: 18)
    }
}

// MARK: - Done

private struct SmartScanDone: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirmingEmpty = false

    var body: some View {
        let cleaned = model.smartScan.cleanedBytes
        VStack(spacing: BSSpacing.xl) {
            Spacer(minLength: BSSpacing.xl)
            HeroEmblem(symbol: cleaned > 0 ? "checkmark" : "minus", tint: cleaned > 0 ? BSColor.active : BSColor.protected)
            VStack(spacing: BSSpacing.xs) {
                Text(cleaned > 0 ? "\(branchSpaceFormatBytes(cleaned)) cleaned" : "Nothing was cleaned")
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                if let storage = model.volumeStorage {
                    Text("\(branchSpaceFormatBytes(storage.availableBytes)) free on your disk")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            if model.trashedBytes >= 100_000_000 {
                HStack(spacing: BSSpacing.m) {
                    Image(systemName: "trash.fill")
                        .font(.title2)
                        .foregroundStyle(BSColor.warning)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(branchSpaceFormatBytes(model.trashedBytes)) is in the Trash")
                            .font(.headline)
                            .monospacedDigit()
                        Text("Empty it to get the space back.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: BSSpacing.m)
                    Button(model.isEmptyingTrash ? "Emptying…" : "Empty") { isConfirmingEmpty = true }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                        .disabled(model.isEmptyingTrash)
                }
                .padding(BSSpacing.l)
                .frame(maxWidth: 480)
                .glassEffect(.regular, in: .rect(cornerRadius: BSRadius.hero))
                .confirmationDialog("Empty BranchSpace's items from the Trash?", isPresented: $isConfirmingEmpty) {
                    Button("Empty \(branchSpaceFormatBytes(model.trashedBytes))", role: .destructive) { model.emptyBranchSpaceTrash() }
                } message: {
                    Text("Only folders BranchSpace moved there are deleted. Put Back won't be possible for them afterwards.")
                }
            }
            Spacer(minLength: BSSpacing.xl)
            BigRoundButton(title: "Done") { model.smartScan.phase = .idle }
            Spacer().frame(height: BSSpacing.l)
        }
        .padding(BSSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
