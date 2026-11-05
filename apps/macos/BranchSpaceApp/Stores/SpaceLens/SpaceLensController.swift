import AppKit
import Foundation
import Observation

/// Space Lens: a bubble map of what fills a folder, to drill into and clear by hand. Free.
@MainActor
@Observable
final class SpaceLensController {
    enum Phase: Equatable {
        case idle
        case scanning
        case ready
        case failed(String)
    }

    /// What was just moved to the Trash, so it can be put back.
    struct Removal: Equatable {
        let items: [(original: URL, trashed: URL)]
        let bytes: UInt64

        static func == (lhs: Removal, rhs: Removal) -> Bool {
            lhs.bytes == rhs.bytes && lhs.items.map(\.trashed) == rhs.items.map(\.trashed)
        }
    }

    private(set) var phase: Phase = .idle
    /// The folder to scan. Home until someone picks another.
    var target: URL = FileManager.default.homeDirectoryForCurrentUser
    /// The way down: the scanned folder first, the folder on screen last.
    private(set) var stack: [LensNode] = []
    /// Items checked in the folder on screen.
    var selection = Set<String>()
    /// The bubble or row under the pointer, so both light up together.
    var hovered: String?
    private(set) var scannedItems = 0
    private(set) var scannedBytes: UInt64 = 0
    /// True while a folder that wasn't kept is scanned to open it.
    private(set) var isOpeningFolder = false
    private(set) var isRemoving = false
    private(set) var lastRemoval: Removal?
    private(set) var lastScannedAt: Date?

    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private let home = FileManager.default.homeDirectoryForCurrentUser

    var current: LensNode? { stack.last }

    var selectedNodes: [LensNode] {
        current?.children.filter { selection.contains($0.id) } ?? []
    }

    var selectedBytes: UInt64 { selectedNodes.reduce(0) { $0 + $1.bytes } }

    var targetName: String { displayName(for: target) }

    func displayName(for url: URL) -> String {
        SpaceLensScanner.samePath(url, home) ? "Home" : url.lastPathComponent
    }

    func verdict(for node: LensNode) -> SpaceLensSafety.Verdict { SpaceLensSafety.verdict(for: node, home: home) }

    // MARK: Scanning

    func scan(_ url: URL? = nil) {
        if let url { target = url }
        scanTask?.cancel()
        phase = .scanning
        stack = []
        selection = []
        lastRemoval = nil
        scannedItems = 0
        scannedBytes = 0
        let root = target
        let progress = LensProgress()
        let name = displayName(for: root)
        scanTask = Task { [weak self] in
            let work = Task.detached(priority: .userInitiated) { try SpaceLensScanner().scan(root, progress: progress) }
            // Show the live count while it walks.
            let ticker = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    let now = progress.snapshot
                    self?.scannedItems = now.items
                    self?.scannedBytes = now.bytes
                    try? await Task.sleep(for: .milliseconds(150))
                }
            }
            let result = await withTaskCancellationHandler {
                await work.result
            } onCancel: {
                work.cancel()
            }
            ticker.cancel()
            guard let self, !Task.isCancelled else { return }
            switch result {
            case .success(let node):
                self.stack = [node.renamed(name)]
                self.phase = .ready
                self.lastScannedAt = Date()
            case .failure(let error):
                self.phase = error is CancellationError ? .idle : .failed(error.localizedDescription)
            }
        }
    }

    /// Lets the user pick a folder to scan.
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose a folder for Space Lens"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = target
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in self?.scan(url) }
        }
    }

    func cancel() {
        scanTask?.cancel()
        scanTask = nil
        phase = stack.isEmpty ? .idle : .ready
    }

    /// Back to the start screen.
    func reset() {
        cancel()
        stack = []
        selection = []
        phase = .idle
    }

    // MARK: Moving around

    /// Opens a folder in the map. A folder whose contents weren't kept is scanned first.
    func open(_ node: LensNode) {
        guard node.isDirectory, node.kind != .grouped, !isOpeningFolder else { return }
        selection = []
        hovered = nil
        guard node.isTruncated || (node.children.isEmpty && node.bytes > 0) else {
            stack.append(node)
            return
        }
        isOpeningFolder = true
        let url = node.url
        Task { [weak self] in
            let fresh = try? await Task.detached(priority: .userInitiated) {
                try SpaceLensScanner(keptDepth: 2).scan(url, progress: LensProgress())
            }.value
            guard let self else { return }
            self.isOpeningFolder = false
            if let fresh { self.stack.append(fresh.renamed(node.name)) }
        }
    }

    /// Goes back up to `index` in the path (0 is the scanned folder).
    func goUp(to index: Int) {
        guard index >= 0, index < stack.count - 1 else { return }
        stack.removeLast(stack.count - 1 - index)
        selection = []
        hovered = nil
    }

    func goBack() { goUp(to: stack.count - 2) }

    func toggle(_ node: LensNode) {
        guard verdict(for: node).isAllowed else { return }
        if selection.contains(node.id) { selection.remove(node.id) } else { selection.insert(node.id) }
    }

    // MARK: Removing

    /// Moves the checked items to the Trash and takes them out of the map. Returns what moved.
    func removeSelected() async -> Removal? {
        let nodes = selectedNodes.filter { verdict(for: $0).isAllowed }
        guard !nodes.isEmpty, !isRemoving else { return nil }
        isRemoving = true
        defer { isRemoving = false }
        let urls = nodes.map(\.url)
        let moved = await Task.detached(priority: .userInitiated) { () -> [(URL, URL?)] in
            urls.map { url in
                var resulting: NSURL?
                do {
                    try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
                    return (url, resulting as URL? ?? url)
                } catch {
                    return (url, nil)
                }
            }
        }.value
        let movedPaths = Set(moved.compactMap { $0.1 == nil ? nil : $0.0.path })
        let removedNodes = nodes.filter { movedPaths.contains($0.url.path) }
        guard !removedNodes.isEmpty else { return nil }
        // Take them out of the folder on screen and shrink every folder above it.
        guard var updated = current else { return nil }
        for node in removedNodes { updated = updated.replacingChild(node.id, with: nil) }
        replaceCurrent(with: updated)
        selection = []
        let removal = Removal(
            items: moved.compactMap { pair in pair.1.map { (original: pair.0, trashed: $0) } },
            bytes: removedNodes.reduce(0) { $0 + $1.bytes }
        )
        lastRemoval = removal
        return removal
    }

    /// Hides the Undo banner; what moved stays in the Trash.
    func dismissRemoval() {
        lastRemoval = nil
    }

    /// Puts the last removal back where it was, then measures the folder on screen again.
    func undoRemoval() {
        guard let removal = lastRemoval else { return }
        lastRemoval = nil
        let items = removal.items
        Task { [weak self] in
            await Task.detached(priority: .userInitiated) {
                for item in items where !FileManager.default.fileExists(atPath: item.original.path) {
                    try? FileManager.default.moveItem(at: item.trashed, to: item.original)
                }
            }.value
            self?.reloadCurrent()
        }
    }

    /// Measures the folder on screen again and puts the fresh figures in the path.
    func reloadCurrent() {
        guard let node = current else { return }
        let url = node.url
        isOpeningFolder = true
        Task { [weak self] in
            let fresh = try? await Task.detached(priority: .userInitiated) {
                try SpaceLensScanner(keptDepth: 2).scan(url, progress: LensProgress())
            }.value
            guard let self else { return }
            self.isOpeningFolder = false
            if let fresh, self.current?.id == node.id { self.replaceCurrent(with: fresh.renamed(node.name)) }
        }
    }

    private func replaceCurrent(with node: LensNode) {
        guard let old = stack.last else { return }
        stack[stack.count - 1] = node
        var child = node
        var oldID = old.id
        for index in stride(from: stack.count - 2, through: 0, by: -1) {
            let parent = stack[index].replacingChild(oldID, with: child)
            oldID = stack[index].id
            stack[index] = parent
            child = parent
        }
    }
}
