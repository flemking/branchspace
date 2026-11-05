import Foundation
import BranchSpaceModels
import DeveloperData

/// Developer data that rebuilds itself completely, cleaned by moving its folders to the Trash.
///
/// Only targets on this list: everything in them comes back by itself (Xcode rebuilds DerivedData, package managers
/// download again, editors recreate their caches). Archives, toolchains, models and agent sessions are not on it —
/// they hold things you may want and stay in Developer Data for you to decide.
enum DevDataTrashing {
    static let safeTargetIDs: Set<String> = ["xcode-deriveddata", "npx", "cargo", "gradle", "vscode-cache", "cursor-cache"]

    static func isSafe(_ target: DevDataTarget) -> Bool {
        target.cleaning == .trash && safeTargetIDs.contains(target.id)
    }

    /// Moves `measurement`'s folders to the Trash, with a receipt written first so Put Back and "Empty BranchSpace's
    /// Trash" both work afterwards. Nothing moves while the tool that uses it is running.
    @MainActor
    static func run(_ measurement: DevDataMeasurement, history: ReceiptWriting, guardian: InUseGuard = InUseGuard()) async -> ReliefStepResult {
        let target = measurement.target
        guard isSafe(target), !measurement.locations.isEmpty else { return .skipped("Nothing to move.") }
        if let reason = guardian.check(names: target.inUseProcesses, paths: measurement.locations).blockingReason {
            return .skipped(reason)
        }

        let receiptID = UUID().uuidString
        let planned = CleanupReceipt(
            id: receiptID, projectID: "devdata:\(target.id)", mode: .trash, createdAt: Date(),
            paths: measurement.locations.map(\.path), estimatedBytes: 0, status: .planned, wakeCommand: nil,
            repositoryName: target.name
        )
        do {
            try await history.insertPlannedReceipt(planned)
        } catch {
            return .failed("BranchSpace couldn't record this cleanup, so it didn't run it.")
        }

        let locations = measurement.locations
        let results = await Task.detached(priority: .userInitiated) { locations.map { DevDataTrashing.trash($0) } }.value
        for (ordinal, result) in results.enumerated() {
            try? await history.appendResult(receiptID: receiptID, ordinal: ordinal, result: result)
        }
        let moved = results.filter { if case .trashed = $0.outcome { return true } else { return false } }
        let status: CleanupStatus = moved.count == results.count ? .completed : (moved.isEmpty ? .failed : .partial)
        let bytes = moved.isEmpty ? 0 : measurement.freeableBytes
        try? await history.finalizeReceipt(id: receiptID, status: status, paths: moved.map(\.path), estimatedBytes: bytes)

        if moved.isEmpty {
            let reason = results.compactMap { if case .failed(let message) = $0.outcome { return message } else { return nil } }.first
            return .failed(reason ?? "It couldn't be moved to the Trash.")
        }
        return .freed(bytes)
    }

    /// Moves one folder to the Trash and records where it went, with the identity Put Back checks.
    nonisolated static func trash(_ url: URL) -> CandidateResult {
        do {
            var resulting: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
            guard let trashed = resulting as URL? else {
                return CandidateResult(path: url.path, outcome: .trashed(trashPath: url.path, device: nil, inode: nil))
            }
            var info = stat()
            guard lstat(trashed.path, &info) == 0 else {
                return CandidateResult(path: url.path, outcome: .trashed(trashPath: trashed.path, device: nil, inode: nil))
            }
            return CandidateResult(path: url.path, outcome: .trashed(trashPath: trashed.path, device: Int64(info.st_dev), inode: UInt64(info.st_ino)))
        } catch {
            return CandidateResult(path: url.path, outcome: .failed(message: error.localizedDescription))
        }
    }
}
