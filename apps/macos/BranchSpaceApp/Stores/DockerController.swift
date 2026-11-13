import Foundation
import Observation
import DeveloperData

/// Docker's images, build cache, containers and volumes, read from Docker itself.
@MainActor
@Observable
final class DockerController {
    enum Tab: String, CaseIterable, Identifiable {
        case images, buildCache, containers, volumes
        var id: String { rawValue }
        var title: String {
            switch self {
            case .images: "Images"
            case .buildCache: "Build Cache"
            case .containers: "Containers"
            case .volumes: "Volumes"
            }
        }
    }

    private(set) var inventory: DockerInventory?
    /// Called after each successful read (the build-cache history records it).
    @ObservationIgnored var onLoaded: ((DockerInventory) -> Void)?
    /// False once Docker was asked and didn't answer (not installed, or its engine isn't running).
    private(set) var isAvailable: Bool?
    private(set) var isLoading = false
    private(set) var lastLoadedAt: Date?
    var tab: Tab = .images
    var imageSelection = Set<DockerInventory.Image.ID>()

    private let reader: @Sendable () async -> DockerInventory?

    init(reader: @escaping @Sendable () async -> DockerInventory? = { await DockerInventory.read() }) {
        self.reader = reader
    }

    func refreshIfStale(now: Date = Date()) {
        if let last = lastLoadedAt, now.timeIntervalSince(last) < 120, inventory != nil { return }
        refresh()
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        let reader = self.reader
        let owner = self
        Task {
            let inventory = await reader()
            owner.inventory = inventory
            owner.isAvailable = inventory != nil
            if let inventory { owner.onLoaded?(inventory) }
            owner.lastLoadedAt = Date()
            owner.isLoading = false
            // Keep only selections that still exist and can be removed.
            let removable = Set(inventory?.images.filter { !$0.isInUse }.map(\.id) ?? [])
            owner.imageSelection = owner.imageSelection.intersection(removable)
        }
    }

    /// The selected images that can be removed (never one a container uses), with every name of each: removing an
    /// image removes all its names.
    var selectedRemovableImages: [DockerInventory.Image] {
        guard let inventory else { return [] }
        return inventory.allNames(of: inventory.images.filter { imageSelection.contains($0.id) && !$0.isInUse })
    }

    /// How many images the selection removes, each counted once however many names it has.
    var selectedImageCount: Int { Set(selectedRemovableImages.map(\.imageID)).count }

    func selectAllUnused() {
        imageSelection = Set(inventory?.unusedImages.map(\.id) ?? [])
    }
}
