import SwiftUI
import DeveloperData

/// Docker at a glance: what it uses split three ways, the build cache over time, and three lanes — Safe to remove
/// (ticked for you), Check first (volumes, never ticked for you, removed only after a warning) and Keeps running
/// (never touched).
struct DockerView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmsVolumes = false
    @State private var showsEveryItem = false
    @State private var tab = DockerEveryItem.Tab.images

    var body: some View {
        let docker = model.docker
        Group {
            if let inventory = docker.inventory {
                if inventory.images.isEmpty && inventory.containers.isEmpty && inventory.volumes.isEmpty && inventory.buildCache.totalBytes == 0 {
                    BSEmptyState(title: "Docker is empty", systemImage: "shippingbox",
                                 detail: "No images, containers, volumes or build cache yet.")
                } else {
                    content(inventory, DockerLanes(inventory))
                }
            } else if docker.isAvailable == false {
                BSEmptyState(
                    title: "Docker isn't running",
                    systemImage: "shippingbox",
                    detail: "Start OrbStack or Docker Desktop, then try again. BranchSpace asks Docker what it holds — it never reads its disk directly.",
                    actionTitle: "Try Again",
                    action: { docker.refresh() }
                )
            } else {
                ProgressView("Asking Docker…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toolbar {
            ToolbarItem {
                Button(showsEveryItem ? "Overview" : "Every item") { withAnimation(BSMotion.snappy) { showsEveryItem.toggle() } }
                    .disabled(docker.inventory == nil)
                    .help(showsEveryItem ? "Back to the lanes" : "Every image, container, volume and build cache, as a list")
            }
            ToolbarItem {
                Button { docker.refresh() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .disabled(docker.isLoading)
                    .help("Ask Docker again")
            }
        }
        .task { docker.refreshIfStale() }
    }

    private func content(_ inventory: DockerInventory, _ lanes: DockerLanes) -> some View {
        let docker = model.docker
        let selected = lanes.selected(excluding: docker.deselected)
        let volumes = lanes.selectedVolumes(docker.tickedVolumes)
        let count = selected.count + volumes.count
        let bytes = (selected + volumes).reduce(0) { $0 + $1.bytes }
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if showsEveryItem {
                    everyItem(inventory, lanes)
                } else {
                    HStack(alignment: .top, spacing: 18) {
                        DockerUsageCard(lanes: lanes)
                        DockerCacheCard(points: model.trends.dockerCache, reclaimable: lanes.safe.contains { $0.id == DockerLanes.buildCacheID })
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                        safeLane(lanes)
                        checkLane(lanes)
                        keptLane(lanes)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
        }
        .bsPage()
        .bsActionBar(
            count: count == 0 ? "Nothing selected" : "\(count) selected",
            note: volumes.isEmpty ? "Runs docker builder prune and docker image rm for exactly these."
                : "\(volumes.count) volume\(volumes.count == 1 ? "" : "s") included — volumes are deleted, not moved to the Trash.",
            title: bytes > 0 ? "Clean \(branchSpaceFormatBytes(bytes))" : "Clean",
            isEnabled: count > 0 && model.relief.phase != .running
        ) {
            if volumes.isEmpty { clean(selected, volumes: []) } else { confirmsVolumes = true }
        }
        .confirmationDialog(
            "Remove \(volumes.count) Docker volume\(volumes.count == 1 ? "" : "s") for good?",
            isPresented: $confirmsVolumes, titleVisibility: .visible
        ) {
            Button("Remove \(branchSpaceFormatBytes(volumes.reduce(0) { $0 + $1.bytes })) of Volumes", role: .destructive) {
                clean(selected, volumes: volumes)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(DockerView.list(volumes.map(\.name))). Volumes can hold databases and uploads. They don't go to the Trash, so Put Back can't bring them back. Docker refuses any volume a container is using.")
        }
    }

    private func clean(_ selected: [DockerLanes.Row], volumes: [DockerLanes.Row]) {
        model.cleanUpDocker(imageIDs: Set(selected.map(\.id)), buildCache: selected.contains { $0.id == DockerLanes.buildCacheID },
                            volumeNames: Set(volumes.map(\.id)))
    }

    private static func list(_ names: [String]) -> String {
        names.count <= 3 ? names.joined(separator: ", ") : names.prefix(3).joined(separator: ", ") + " and \(names.count - 3) more"
    }

    // MARK: Every item

    private func everyItem(_ inventory: DockerInventory, _ lanes: DockerLanes) -> some View {
        let items = DockerEveryItem.items(tab, inventory: inventory, lanes: lanes)
        return VStack(alignment: .leading, spacing: 14) {
            Picker("Show", selection: $tab) {
                ForEach(DockerEveryItem.Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            VStack(spacing: 0) {
                if items.isEmpty {
                    Text("Nothing here.").font(BSType.meta).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 14)
                }
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider().opacity(0.6) }
                    itemRow(item).padding(.horizontal, 16).frame(minHeight: 52)
                }
            }
            .bsCard(padding: 0)
            Text("Images a container uses, every container, and every volume a container is attached to stay. Unattached volumes can hold old databases, so none is ticked for you.")
                .font(BSType.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func itemRow(_ item: DockerEveryItem.Item) -> some View {
        @Bindable var docker = model.docker
        let isOn: Binding<Bool> = switch item.tick {
        case .safe: Binding(get: { !docker.deselected.contains(item.id) },
                            set: { on in if on { docker.deselected.remove(item.id) } else { docker.deselected.insert(item.id) } })
        case .volume: Binding(get: { docker.tickedVolumes.contains(item.id) },
                              set: { on in if on { docker.tickedVolumes.insert(item.id) } else { docker.tickedVolumes.remove(item.id) } })
        case .locked: .constant(false)
        }
        let color: Color = switch item.status {
        case .unused: BSColor.accent
        case .inUse, .running: BSKindColor.free
        case .unattached: BSKindColor.warning
        case .stopped, .recent: .secondary
        }
        return HStack(spacing: 12) {
            Toggle("Select \(item.name)", isOn: isOn)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(item.tick == .locked)
                .help(item.tick == .locked ? "BranchSpace never touches this." : "")
                .accessibilityHint(item.tick == .volume ? "Removing a volume can't be undone" : "")
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(item.monospaced ? .system(size: 12, weight: .medium, design: .monospaced) : BSType.bodyMedium)
                    .lineLimit(1).truncationMode(.middle)
                Text(item.detail).font(BSType.meta).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(item.status.rawValue)
                .font(BSType.caption)
                .foregroundStyle(color)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Capsule().fill(color.opacity(0.16)))
            Text(branchSpaceFormatBytes(item.bytes)).font(BSType.bodyMedium).monospacedDigit().frame(minWidth: 70, alignment: .trailing)
        }
        .help(item.name)
    }

    // MARK: Lanes

    private func safeLane(_ lanes: DockerLanes) -> some View {
        @Bindable var docker = model.docker
        return DockerLane(title: "Safe to remove", detail: "Nothing uses these. Docker pulls or rebuilds them when needed.",
                          rows: lanes.safe, accented: true,
                          empty: "Nothing to clean: every image is in use and no build cache is spare.") { row in
            Toggle(isOn: Binding(
                get: { !docker.deselected.contains(row.id) },
                set: { on in if on { docker.deselected.remove(row.id) } else { docker.deselected.insert(row.id) } }
            )) { DockerRowLabel(row: row, monospaced: row.id != DockerLanes.buildCacheID) }
            .toggleStyle(.checkbox)
        }
    }

    private func checkLane(_ lanes: DockerLanes) -> some View {
        @Bindable var docker = model.docker
        return DockerLane(title: "Check first", symbol: "exclamationmark.triangle.fill", tint: BSKindColor.warning,
                          detail: "Volumes no container is attached to. They can hold old databases, so none is ticked for you.",
                          footer: "Removed volumes don't go to the Trash. Tick only one you're sure about; you'll be asked again.",
                          rows: lanes.check, empty: "Every volume is attached to a container.") { row in
            Toggle(isOn: Binding(
                get: { docker.tickedVolumes.contains(row.id) },
                set: { on in if on { docker.tickedVolumes.insert(row.id) } else { docker.tickedVolumes.remove(row.id) } }
            )) { DockerRowLabel(row: row, monospaced: true) }
            .toggleStyle(.checkbox)
            .accessibilityHint("Removing a volume can't be undone")
        }
    }

    private func keptLane(_ lanes: DockerLanes) -> some View {
        DockerLane(title: "Keeps running", symbol: "lock.fill", detail: "BranchSpace never touches these.",
                   rows: lanes.kept, empty: "Nothing in use right now.") { row in
            DockerRowLabel(row: row, monospaced: false)
        }
    }
}

// MARK: - Cards

private struct DockerUsageCard: View {
    let lanes: DockerLanes

    var body: some View {
        let parts = [
            ChartPart(id: "in-use", label: "In use", value: Double(lanes.inUseBytes), color: BSKindColor.system),
            ChartPart(id: "safe", label: "Safe to remove", value: Double(lanes.safeBytes), color: BSColor.accent),
            ChartPart(id: "check", label: "Check first", value: Double(lanes.checkBytes), color: BSKindColor.warning)
        ]
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(branchSpaceFormatBytes(lanes.totalBytes)).font(BSType.figure).monospacedDigit()
                Text("used by Docker").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            ProportionBar(parts: parts, height: 18)
            HStack(alignment: .top, spacing: 10) {
                ForEach(parts) { part in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2).fill(part.color).frame(width: 8, height: 8)
                            Text(part.label).font(BSType.meta).foregroundStyle(.secondary)
                        }
                        Text(branchSpaceFormatBytes(UInt64(part.value)))
                            .font(BSType.lexend(20, .bold, relativeTo: .title2))
                            .foregroundStyle(part.id == "in-use" ? Color.primary : part.color)
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .bsCard(radius: BSRadiusV2.hero, padding: 20)
    }
}

private struct DockerCacheCard: View {
    let points: [TrendPoint]
    let reclaimable: Bool
    @State private var hoverLabel: String?

    var body: some View {
        let recent = DockerLanes.lastTwoWeeks(points)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Build cache").font(BSType.title)
                Spacer()
                Text(hoverLabel ?? recent.last.map { "\(branchSpaceFormatBytes(UInt64($0.value))) now" } ?? "")
                    .font(BSType.meta)
                    .foregroundStyle(hoverLabel == nil ? .secondary : .primary)
                    .monospacedDigit()
            }
            if !recent.isEmpty {
                TrendChart(points: recent, color: BSKindColor.docker, height: 110, showsDates: false, hoverLabel: $hoverLabel)
                HStack {
                    Text(DockerLanes.axisStart(recent[0].date))
                    Spacer()
                    Text("Today")
                }
                .font(BSType.caption)
                .foregroundStyle(.secondary)
            }
            if let change = DockerLanes.todayChange(points) {
                let headline = Text(DockerLanes.changeText(change))
                    .foregroundStyle(change >= 1_000_000 ? BSKindColor.warning : .secondary)
                    .fontWeight(.semibold)
                Text("\(headline)\(reclaimable ? " Cache no build used in \(DockerLanes.staleCacheDays) days is in Safe to remove." : "")")
                    .font(BSType.meta)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                BSTag(text: "Collecting history…")
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .bsCard(radius: BSRadiusV2.hero, padding: 20)
    }
}

// MARK: - Lane

private struct DockerLane<Row: View>: View {
    let title: String
    var symbol: String?
    var tint: Color?
    let detail: String
    var footer: String?
    let rows: [DockerLanes.Row]
    var accented = false
    let empty: String
    @ViewBuilder let row: (DockerLanes.Row) -> Row
    @State private var showsAll = false

    private let limit = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Label {
                    Text(title).font(BSType.bodyMedium)
                } icon: {
                    if let symbol { Image(systemName: symbol).foregroundStyle(tint ?? .secondary) }
                }
                Text(detail).font(BSType.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            if rows.isEmpty {
                Divider().opacity(0.6)
                Text(empty).font(BSType.meta).foregroundStyle(.secondary)
                    .padding(.horizontal, 16).padding(.vertical, 12)
            }
            ForEach(showsAll ? rows : Array(rows.prefix(limit))) { item in
                Divider().opacity(0.6)
                row(item).padding(.horizontal, 16).frame(minHeight: 48)
            }
            if rows.count > limit {
                Divider().opacity(0.6)
                Button(showsAll ? "Show fewer" : "Show all \(rows.count)") { withAnimation(BSMotion.snappy) { showsAll.toggle() } }
                    .buttonStyle(.link)
                    .font(BSType.meta)
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
            if let footer {
                Divider().opacity(0.6)
                Text(footer).font(BSType.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        .bsCard(padding: 0, accented: accented)
        .overlay {
            if let tint {
                RoundedRectangle(cornerRadius: BSRadiusV2.card, style: .continuous).strokeBorder(tint.opacity(0.3))
            }
        }
    }
}

private struct DockerRowLabel: View {
    let row: DockerLanes.Row
    let monospaced: Bool

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name)
                    .font(monospaced ? .system(size: 12, weight: .medium, design: .monospaced) : BSType.bodyMedium)
                    .lineLimit(1).truncationMode(.middle)
                Text(row.detail).font(BSType.meta).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(branchSpaceFormatBytes(row.bytes)).font(BSType.bodyMedium).monospacedDigit()
        }
        .padding(.vertical, 6)
        .help(row.name)
    }
}
