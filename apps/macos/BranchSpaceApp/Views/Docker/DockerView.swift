import SwiftUI
import DeveloperData

/// Docker at a glance: what it holds, what could come back, and the safe way to get it back. Only unused images and
/// build cache can be removed; containers and volumes are shown, never touched.
struct DockerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let docker = model.docker
        Group {
            if let inventory = docker.inventory {
                // The window sizes the detail column from its content's ideal height; a geometry reader at the root
                // takes the space the window has instead, as the Worktrees table does.
                GeometryReader { proxy in
                    content(inventory).frame(width: proxy.size.width, height: proxy.size.height)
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
                Button { docker.refresh() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .disabled(docker.isLoading)
                    .help("Ask Docker again")
            }
        }
        .task { docker.refreshIfStale() }
    }

    @ViewBuilder
    private func content(_ inventory: DockerInventory) -> some View {
        @Bindable var docker = model.docker
        VStack(spacing: 0) {
            // The metric strip stretches its tiles to the tallest; fixed to its natural height it can't take the table's.
            DockerHero(inventory: inventory)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, BSSpacing.xl)
                .padding(.top, BSSpacing.l)
            Picker("Show", selection: $docker.tab) {
                ForEach(DockerController.Tab.allCases) { tab in Text(tab.title).tag(tab) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 480)
            .padding(BSSpacing.l)

            // A macOS 26 table below other content asks for the height of all its rows, which stretched the window's
            // content past its bounds. The geometry reader takes only the space left and gives the table exactly that.
            GeometryReader { proxy in
                Group {
                    switch docker.tab {
                    case .images: DockerImagesTable(inventory: inventory)
                    case .buildCache: DockerBuildCachePane(inventory: inventory)
                    case .containers: DockerContainersTable(inventory: inventory)
                    case .volumes: DockerVolumesTable(inventory: inventory)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

}

// MARK: - Hero

private struct DockerHero: View {
    let inventory: DockerInventory

    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.l) {
            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                Text("Up to").font(.title3).foregroundStyle(.secondary)
                SizeLabel(bytes: inventory.cleanableBytes)
                    .bsHeroNumeral()
                    .foregroundStyle(BSColor.accent)
                Text("can be cleaned from unused images and build cache")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            Text("Docker keeps everything in a virtual disk, and these are its figures for what's inside. Your Mac gets the space back as that disk shrinks, usually within a few minutes. Containers and volumes hold your data, so BranchSpace never touches them.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            MetricStrip {
                MetricTile(label: "Images", value: "\(inventory.images.count)", numericValue: Double(inventory.images.count),
                           footnote: "\(Set(inventory.unusedImages.map(\.imageID)).count) unused · \(branchSpaceFormatBytes(inventory.unusedImageBytes))")
                MetricTile(label: "Build cache", value: branchSpaceFormatBytes(inventory.buildCache.totalBytes), numericValue: Double(inventory.buildCache.totalBytes),
                           footnote: "\(branchSpaceFormatBytes(inventory.buildCache.reclaimableBytes)) unused")
                MetricTile(label: "Containers", value: "\(inventory.containers.count)", numericValue: Double(inventory.containers.count),
                           footnote: "\(inventory.containers.filter(\.isRunning).count) running · never removed")
                MetricTile(label: "Volumes", value: "\(inventory.volumes.count)", numericValue: Double(inventory.volumes.count),
                           footnote: "\(branchSpaceFormatBytes(inventory.volumes.reduce(0) { $0 + $1.sizeBytes })) · never removed")
            }
        }
        .bsGlassPanel()
    }
}

// MARK: - Images

private struct DockerImagesTable: View {
    @Environment(AppModel.self) private var model
    let inventory: DockerInventory
    @State private var sortOrder = [KeyPathComparator(\DockerInventory.Image.uniqueBytes, order: .reverse)]

    var body: some View {
        @Bindable var docker = model.docker
        Table(inventory.images.sorted(using: sortOrder), selection: $docker.imageSelection, sortOrder: $sortOrder) {
            TableColumn("Image", value: \.displayName) { image in
                VStack(alignment: .leading, spacing: 1) {
                    Text(image.displayName).lineLimit(1).truncationMode(.middle)
                    Text(image.otherNames.isEmpty ? image.shortID : "\(image.shortID) · also \(image.otherNames.joined(separator: ", "))")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            TableColumn("Created", value: \.createdSince) { image in
                Text(image.createdSince).foregroundStyle(.secondary)
            }
            .width(ideal: 120)
            TableColumn("Used by", value: \.containers) { image in
                if image.isInUse {
                    Label("\(image.containers) container\(image.containers == 1 ? "" : "s")", systemImage: "lock.fill")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Unused").foregroundStyle(BSColor.accent)
                }
            }
            .width(ideal: 130)
            TableColumn("Size", value: \.sizeBytes) { image in
                Text(branchSpaceFormatBytes(image.sizeBytes)).monospacedDigit().foregroundStyle(.secondary)
            }
            .width(ideal: 80)
            TableColumn("Frees", value: \.uniqueBytes) { image in
                Text(image.isInUse ? "—" : branchSpaceFormatBytes(image.uniqueBytes))
                    .monospacedDigit()
                    .foregroundStyle(image.isInUse ? AnyShapeStyle(.secondary) : AnyShapeStyle(BSColor.accent))
            }
            .width(ideal: 90)
        }
        .bsBottomBar {
            HStack(spacing: BSSpacing.m) {
                let selected = docker.selectedRemovableImages
                Text(selected.isEmpty
                     ? "\(Set(inventory.unusedImages.map(\.imageID)).count) unused images · \(branchSpaceFormatBytes(inventory.unusedImageBytes))"
                     : "\(docker.selectedImageCount) selected · frees \(branchSpaceFormatBytes(DockerInventory.uniqueBytes(of: selected)))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Button("Select All Unused") { docker.selectAllUnused() }
                    .disabled(inventory.unusedImages.isEmpty)
                Button {
                    if let plan = DevDataCleaningPlan.dockerImages(selected) { model.reviewDeveloperDataCleanup(plan) }
                } label: {
                    HStack(spacing: BSSpacing.xs) {
                        Text(selected.isEmpty ? "Remove…" : "Remove \(docker.selectedImageCount)…")
                        if !model.isPro { ProBadge() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(selected.isEmpty)
                .help("Images a container uses can't be removed here")
            }
            .padding(.horizontal, BSSpacing.l)
            .padding(.vertical, BSSpacing.s)
        }
    }
}

// MARK: - Build cache

private struct DockerBuildCachePane: View {
    @Environment(AppModel.self) private var model
    let inventory: DockerInventory

    var body: some View {
        Form {
            Section {
                LabeledContent("Cache entries", value: "\(inventory.buildCache.entries)")
                LabeledContent("Total", value: branchSpaceFormatBytes(inventory.buildCache.totalBytes)).monospacedDigit()
                LabeledContent("Not used by any build", value: branchSpaceFormatBytes(inventory.buildCache.reclaimableBytes)).monospacedDigit()
            } footer: {
                Text("Build cache speeds up rebuilding images. It's safe to remove: builds recreate what they need.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Clean") {
                cleanRow(title: "Keep what's in use", detail: "Removes cache no build references (docker builder prune -f).", everything: false)
                cleanRow(title: "Clean everything", detail: "Removes all build cache; the next build of each image takes longer (docker builder prune -a -f).", everything: true)
            }
        }
        .formStyle(.grouped)
    }

    private func cleanRow(title: String, detail: String, everything: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button {
                let estimate = everything ? inventory.buildCache.totalBytes : inventory.buildCache.reclaimableBytes
                model.reviewDeveloperDataCleanup(.dockerBuildCache(everything: everything, estimatedBytes: estimate))
            } label: {
                HStack(spacing: BSSpacing.xs) {
                    Text("Run…")
                    if !model.isPro { ProBadge() }
                }
            }
            .disabled(inventory.buildCache.totalBytes == 0)
        }
    }
}

// MARK: - Containers and volumes (read-only)

private struct DockerContainersTable: View {
    let inventory: DockerInventory

    var body: some View {
        Table(inventory.containers.sorted { ($0.isRunning ? 0 : 1, $0.name) < ($1.isRunning ? 0 : 1, $1.name) }) {
            TableColumn("Name") { container in Text(container.name).lineLimit(1).truncationMode(.middle) }
            TableColumn("Image") { container in Text(container.image).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary) }
            TableColumn("State") { container in
                Label(container.isRunning ? "Running" : "Stopped", systemImage: container.isRunning ? "play.circle.fill" : "stop.circle")
                    .foregroundStyle(container.isRunning ? BSColor.active : .secondary)
            }
            .width(ideal: 100)
            TableColumn("Status") { container in Text(container.status).foregroundStyle(.secondary).lineLimit(1) }
        }
        .bsBottomBar {
            Label("Containers can hold changes made inside them, so BranchSpace never removes them. Use Docker to delete one you're sure about.", systemImage: "lock.shield")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, BSSpacing.l)
                .padding(.vertical, BSSpacing.s)
        }
    }
}

private struct DockerVolumesTable: View {
    let inventory: DockerInventory

    var body: some View {
        Table(inventory.volumes.sorted { $0.sizeBytes > $1.sizeBytes }) {
            TableColumn("Volume") { volume in
                Text(volume.isAnonymous ? "Anonymous volume \(volume.name.prefix(12))" : volume.name)
                    .lineLimit(1).truncationMode(.middle)
            }
            TableColumn("Used by") { volume in
                Text(volume.isInUse ? "\(volume.links) container\(volume.links == 1 ? "" : "s")" : "No container")
                    .foregroundStyle(.secondary)
            }
            .width(ideal: 120)
            TableColumn("Size") { volume in
                Text(branchSpaceFormatBytes(volume.sizeBytes)).monospacedDigit().foregroundStyle(.secondary)
            }
            .width(ideal: 90)
        }
        .bsBottomBar {
            Label("Volumes hold databases, uploads and other data, so BranchSpace never removes them — even unused ones.", systemImage: "lock.shield")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, BSSpacing.l)
                .padding(.vertical, BSSpacing.s)
        }
    }
}
