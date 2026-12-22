import Foundation
import Observation
import BranchSpaceModels
import DeveloperData

/// What a Developer Data cleanup will do, described for its review and its receipt.
struct DevDataCleaningPlan {
    /// The receipt's `devdata:<id>` (`devdata:auto:<id>` for an automatic prune, so Smart Care can tell them apart).
    var receiptID: String
    let name: String
    let title: String
    let commands: [ToolCommand]
    let estimatedBytes: UInt64
    let whySafe: String
    let untouched: [String]
    let restore: String
    let locations: [URL]
    let guardNames: [String]
    let freed: DevDataCleaner.FreedMeasure
    let isDocker: Bool
    /// The catalog target to measure again afterwards. Docker cleanups measure Docker again instead.
    let remeasureTargetID: String?
    /// What moves to the Trash, with Put Back, instead of running commands.
    var trashItems: [DevDataItem] = []
    var isTrash: Bool { !trashItems.isEmpty }
    /// Folders nothing may be running from. A Trash cleanup checks each item instead, right before moving it.
    var guardPaths: [URL] { isTrash ? [] : locations }
    /// Simulator runtimes: each command frees a known size.
    var freedPerCommand: Bool { if case .perCommand(let bytes) = freed { !bytes.isEmpty } else { false } }

    static let projectsAndSettings = ["Your projects, source code and uncommitted work", "Settings and history of every tool"]
    static let dockerKeeps = ["Containers — running or stopped — and their data", "Volumes (databases, uploads) and Linux machines"]

    /// Cleaning a catalog target at a level: its items to the Trash, its simulator runtimes deleted one by one, or its
    /// own commands.
    static func target(_ measurement: DevDataMeasurement, level: DevDataCleanLevel) -> DevDataCleaningPlan? {
        let target = measurement.target
        if case .trash = target.cleaning {
            guard let items = measurement.items(for: level) else { return nil }
            let count = items.count
            return DevDataCleaningPlan(
                receiptID: target.id, name: target.name,
                title: "Move \(count) \(count == 1 ? "item" : "items") of \(target.name) to the Trash", commands: [],
                estimatedBytes: items.reduce(0) { $0 + $1.freeableBytes }, whySafe: target.whySafe,
                untouched: (level == .keepInUse ? ["Anything changed recently, or kept as the newest"] : []) + projectsAndSettings,
                restore: target.restore, locations: measurement.locations, guardNames: target.inUseProcesses,
                freed: .perCommand([]), isDocker: false, remeasureTargetID: target.id, trashItems: items
            )
        }
        if target.probe == .simulatorRuntimes {
            guard let items = measurement.items(for: level) else { return nil }
            return DevDataCleaningPlan(
                receiptID: target.id, name: target.name,
                title: "Delete \(items.map(\.name).joined(separator: ", "))", commands: items.map(SimulatorRuntimes.deleteCommand),
                estimatedBytes: items.reduce(0) { $0 + $1.freeableBytes }, whySafe: target.whySafe,
                untouched: ["Your simulators and their apps' data"] + (level == .keepInUse ? ["The newest runtime of each platform"] : []),
                restore: target.restore, locations: [], guardNames: target.inUseProcesses,
                freed: .perCommand(items.map(\.freeableBytes)), isDocker: false, remeasureTargetID: target.id
            )
        }
        guard let commands = target.cleaning.commands(for: level) else { return nil }
        let isDocker = target.probe == .docker
        // A fresh map measurement saves walking the folders twice.
        let before = Date().timeIntervalSince(measurement.measuredAt) < 10 * 60 ? measurement.freeableBytes : nil
        return DevDataCleaningPlan(
            receiptID: target.id, name: target.name, title: "\(level.title): \(target.name)", commands: commands,
            estimatedBytes: level == .keepInUse ? measurement.keepInUseBytes : measurement.freeableBytes, whySafe: target.whySafe,
            untouched: (isDocker ? dockerKeeps : []) + projectsAndSettings, restore: target.restore,
            // A Docker engine's folder is never touched or checked: Docker itself refuses to remove what's in use.
            locations: isDocker ? [] : measurement.locations, guardNames: target.inUseProcesses,
            freed: isDocker ? .dockerReported : .measure(target, locations: measurement.locations, before: before),
            isDocker: isDocker, remeasureTargetID: isDocker ? nil : target.id
        )
    }

    /// Removing unused Docker images. Pass every name of each image (`DockerInventory.allNames(of:)`): an image with
    /// several names is removed by all of them. Images a container uses are never included.
    static func dockerImages(_ images: [DockerInventory.Image]) -> DevDataCleaningPlan? {
        let removable = images.filter { !$0.isInUse }
        guard let command = DockerInventory.removeCommand(for: removable) else { return nil }
        let count = Set(removable.map(\.imageID)).count
        let multiNamed = count < removable.count || removable.contains { $0.names.count > 1 }
        return DevDataCleaningPlan(
            receiptID: "docker-images", name: "Docker images",
            title: "Remove \(count) unused image\(count == 1 ? "" : "s")", commands: [command],
            estimatedBytes: DockerInventory.uniqueBytes(of: removable),
            whySafe: "No container uses \(count == 1 ? "it" : "them"). Layers other images share stay."
                + (multiNamed ? " An image with more than one name is removed by every name." : ""),
            untouched: ["Images a container uses"] + dockerKeeps + projectsAndSettings,
            restore: "`docker pull` or rebuild an image when you need it again.",
            locations: [], guardNames: [], freed: .dockerImages(removable), isDocker: true, remeasureTargetID: nil
        )
    }

    /// Removing Docker volumes no container is attached to, one `docker volume rm` each, never forced, so Docker
    /// refuses any volume a container started using since. Nothing is pre-ticked; the page warns before it runs.
    static func dockerVolumes(_ volumes: [DockerInventory.Volume]) -> DevDataCleaningPlan? {
        let removable = volumes.filter { !$0.isInUse }
        guard !removable.isEmpty else { return nil }
        let count = removable.count
        return DevDataCleaningPlan(
            receiptID: "docker-volumes", name: "Docker volumes",
            title: "Remove \(count) volume\(count == 1 ? "" : "s")",
            commands: removable.map { ToolCommand("docker", ["volume", "rm", $0.name]) },
            estimatedBytes: removable.reduce(0) { $0 + $1.sizeBytes },
            whySafe: "No container is attached to \(count == 1 ? "it" : "them"). You chose \(count == 1 ? "it" : "them") yourself.",
            untouched: ["Volumes a container is attached to", "Containers — running or stopped — and their data"] + projectsAndSettings,
            restore: "Volumes don't go to the Trash: what they held is gone.",
            locations: [], guardNames: [], freed: .perCommand(removable.map(\.sizeBytes)), isDocker: true, remeasureTargetID: nil
        )
    }

    /// Pruning Docker's build cache; with `unusedForDays`, only cache no build used in that many days.
    static func dockerBuildCache(everything: Bool, unusedForDays: Int? = nil, estimatedBytes: UInt64) -> DevDataCleaningPlan {
        let age = unusedForDays.map { ["--filter", "until=\($0 * 24)h"] } ?? []
        return DevDataCleaningPlan(
            receiptID: "docker-build-cache", name: "Docker build cache",
            title: everything ? "Clean all build cache" : unusedForDays.map { "Clean build cache unused for \($0) days" } ?? "Clean unused build cache",
            commands: [ToolCommand("docker", (everything ? ["builder", "prune", "-a", "-f"] : ["builder", "prune", "-f"]) + age)],
            estimatedBytes: estimatedBytes,
            whySafe: everything ? "Builds recreate their cache; the next build of each image takes longer."
                : unusedForDays.map { "Only cache no build references, and none used in the last \($0) days, is removed." }
                    ?? "Only cache no build references is removed.",
            untouched: ["Images and the cache builds are using"] + dockerKeeps + projectsAndSettings,
            restore: "The next build recreates what it needs.",
            locations: [], guardNames: [], freed: .dockerReported, isDocker: true, remeasureTargetID: nil
        )
    }
}

/// One Developer Data cleanup: reviewed first, run with its log in view, recorded in a receipt, and measured afterwards
/// so the figure shown is what actually came back.
@MainActor
@Observable
final class DevDataCleaningSession: Identifiable {
    enum State: Equatable {
        /// Waiting for confirmation. `blockingReason` is set when something in use would stop it.
        case review(blockingReason: String?)
        case running
        /// `problem` is set when part of it didn't work but some space still came back (say, one image of 53).
        case finished(freedBytes: UInt64, problem: String?)
        case failed(String)
    }

    let id = UUID()
    let plan: DevDataCleaningPlan
    private(set) var state: State
    private(set) var log = ""
    /// The receipt a Trash cleanup wrote, for its Put Back toast.
    private(set) var receiptID: String?

    private let cleaner: DevDataCleaner
    private let history: ReceiptWriting
    private let onFinished: @MainActor (DevDataCleaningSession) -> Void

    init(plan: DevDataCleaningPlan, cleaner: DevDataCleaner = DevDataCleaner(), history: ReceiptWriting, onFinished: @escaping @MainActor (DevDataCleaningSession) -> Void) {
        self.plan = plan
        self.cleaner = cleaner
        self.history = history
        self.onFinished = onFinished
        state = .review(blockingReason: cleaner.guardian.check(names: plan.guardNames, paths: plan.guardPaths).blockingReason)
    }

    var isRunning: Bool { state == .running }

    /// Checks again whether something in use blocks it (the user may have quit the app since).
    func recheck() {
        guard case .review = state else { return }
        state = .review(blockingReason: cleaner.guardian.check(names: plan.guardNames, paths: plan.guardPaths).blockingReason)
    }

    func run() {
        guard case .review(nil) = state else { return }
        state = .running
        log = ""
        Task { @MainActor [weak self] in await self?.perform() }
    }

    /// Runs it and returns once it has finished or failed, for callers that chain cleanups without a sheet ("Free space
    /// now", automatic prunes). It is the same run — receipt first, in-use check, measured afterwards — as `run()`.
    func runAndWait() async {
        guard case .review(nil) = state else { return }
        state = .running
        log = ""
        await perform()
    }

    private func perform() async {
        if plan.isTrash { return await performTrash() }
        let receiptID = UUID().uuidString
        let planned = CleanupReceipt(
            id: receiptID, projectID: "devdata:\(plan.receiptID)", mode: .toolCommand, createdAt: Date(),
            paths: plan.locations.map(\.path), estimatedBytes: 0, status: .planned, wakeCommand: nil,
            repositoryName: plan.name, command: plan.commands.map(\.display).joined(separator: " && ")
        )
        // The receipt exists before anything changes, so even an interrupted cleanup is on record.
        do {
            try await history.insertPlannedReceipt(planned)
        } catch {
            state = .failed("BranchSpace couldn't record this cleanup, so it didn't run it. \(error.localizedDescription)")
            return
        }

        let outcome: DevDataCommandOutcome
        do {
            outcome = try await cleaner.run(plan.commands, guardNames: plan.guardNames, guardPaths: plan.locations, freed: plan.freed) { [weak self] text in
                Task { @MainActor in self?.append(text) }
            }
        } catch {
            try? await history.finalizeReceipt(id: receiptID, status: .canceled, paths: [], estimatedBytes: 0)
            state = .failed(error.localizedDescription)
            return
        }

        let result = CandidateResult(
            path: plan.locations.first?.path ?? plan.name,
            outcome: outcome.succeeded ? .removed : .failed(message: outcome.failureReason ?? "It didn't finish.")
        )
        try? await history.appendResult(receiptID: receiptID, ordinal: 0, result: result)
        let status: CleanupStatus = outcome.succeeded ? .completed : (outcome.freedBytes > 0 ? .partial : .failed)
        try? await history.finalizeReceipt(id: receiptID, status: status, paths: plan.locations.map(\.path), estimatedBytes: outcome.freedBytes)

        if outcome.succeeded {
            state = .finished(freedBytes: outcome.freedBytes, problem: nil)
        } else if outcome.freedBytes > 0 {
            state = .finished(freedBytes: outcome.freedBytes, problem: outcome.failureReason ?? "Part of it didn't finish.")
        } else {
            state = .failed(outcome.failureReason ?? "It didn't finish.")
        }
        onFinished(self)
    }

    /// Moves the plan's items to the Trash, one result recorded per item, under a Trash receipt so Activity's Put Back,
    /// the Trash card and Empty Trash treat it like any other cleanup. The figure it finishes with was moved, not freed.
    private func performTrash() async {
        let receiptID = UUID().uuidString
        let planned = CleanupReceipt(
            id: receiptID, projectID: "devdata:\(plan.receiptID)", mode: .trash, createdAt: Date(),
            paths: plan.trashItems.compactMap(\.url?.path), estimatedBytes: 0, status: .planned, wakeCommand: nil,
            repositoryName: plan.name, command: nil
        )
        do {
            try await history.insertPlannedReceipt(planned)
        } catch {
            state = .failed("BranchSpace couldn't record this cleanup, so it didn't run it. \(error.localizedDescription)")
            return
        }

        let outcome: DevDataTrashOutcome
        do {
            let history = self.history
            outcome = try await cleaner.trash(plan.trashItems, inside: plan.locations, guardNames: plan.guardNames) { ordinal, result in
                try await history.appendResult(receiptID: receiptID, ordinal: ordinal, result: result)
            }
        } catch {
            try? await history.finalizeReceipt(id: receiptID, status: .canceled, paths: [], estimatedBytes: 0)
            state = .failed(error.localizedDescription)
            return
        }

        let moved = outcome.results.filter { if case .trashed = $0.outcome { true } else { false } }.map(\.path)
        let problem = outcome.stoppedReason ?? outcome.results.lazy.compactMap { result -> String? in
            switch result.outcome {
            case .failed(let reason), .skipped(let reason): "\((result.path as NSString).lastPathComponent): \(reason)"
            default: nil
            }
        }.first
        let status: CleanupStatus = moved.isEmpty ? .failed : (moved.count == plan.trashItems.count ? .completed : .partial)
        try? await history.finalizeReceipt(id: receiptID, status: status, paths: moved, estimatedBytes: outcome.movedBytes)
        self.receiptID = receiptID

        if moved.isEmpty {
            state = .failed(problem ?? "Nothing could be moved; it may have changed since the scan.")
        } else {
            state = .finished(freedBytes: outcome.movedBytes, problem: status == .completed ? nil : (problem ?? "Some items were skipped."))
        }
        onFinished(self)
    }

    private func append(_ text: String) {
        log += text
        if log.count > 200_000 { log = String(log.suffix(200_000)) }
    }
}

/// The receipt calls a Developer Data cleanup needs; `HistoryStore` provides them.
@MainActor
protocol ReceiptWriting: AnyObject, Sendable {
    func insertPlannedReceipt(_ receipt: CleanupReceipt) async throws
    func appendResult(receiptID: String, ordinal: Int, result: CandidateResult) async throws
    func finalizeReceipt(id: String, status: CleanupStatus, paths: [String], estimatedBytes: UInt64) async throws
}

extension HistoryStore: ReceiptWriting {}
