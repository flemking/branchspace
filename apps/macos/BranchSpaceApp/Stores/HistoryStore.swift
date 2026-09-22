import Foundation
import Observation
import BranchSpaceModels
import BranchSpacePersistence

/// The app's handle on the local history database: it owns the loaded receipts and every save.
///
/// All SQLite work happens off the main actor, inside `HistoryDatabase`. This type stays `@MainActor` so
/// views can read `receipts` directly, and forwards every read and write as an `async` call onto the actor.
@MainActor
@Observable
final class HistoryStore {
    private(set) var receipts: [CleanupReceipt] = []

    private let database = HistoryDatabase()

    init() {
        Task { [weak self] in
            await self?.reloadReceipts()
        }
    }

    /// The reason the history database could not be opened, or `nil` once it has opened successfully.
    /// Any attempt to build or run a cleanup must check this first and refuse if it is non-nil: a
    /// cleanup must never change files without a place to keep its receipt.
    func openFailureReason() async -> String? {
        // `openFailureReason` is a `let` on the actor, so Swift exposes it without an isolation hop.
        database.openFailureReason
    }

    func save(scan snapshot: ScanSnapshot) async throws {
        try await database.save(scan: snapshot)
    }

    func save(receipt: CleanupReceipt) async throws {
        try await database.save(receipt: receipt)
    }

    func save(manifest: CleanupManifest) async throws {
        try await database.save(manifest: manifest)
    }

    // MARK: - Receipt lifecycle
    //
    // Exposed for a later task (recording a planned receipt before any file operation, then filling in
    // results as they happen). Not used by this task's cleanup flow.

    func insertPlannedReceipt(_ receipt: CleanupReceipt) async throws {
        try await database.insertPlannedReceipt(receipt)
    }

    func appendResult(receiptID: String, ordinal: Int, result: CandidateResult) async throws {
        try await database.appendResult(receiptID: receiptID, ordinal: ordinal, result: result)
    }

    func finalizeReceipt(id: String, status: CleanupStatus, paths: [String], estimatedBytes: UInt64) async throws {
        try await database.finalizeReceipt(id: id, status: status, paths: paths, estimatedBytes: estimatedBytes)
    }

    /// Re-reads the receipts, keeping the current list when the read fails.
    func reloadReceipts() async {
        if let loaded = try? await database.receipts() {
            receipts = loaded
        }
    }
}

/// Owns the `SQLiteStore` and runs every SQLite call on its own executor, off the main actor.
private actor HistoryDatabase {
    private var store: SQLiteStore?
    let openFailureReason: String?

    init() {
        do {
            let supportDirectory = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            ).appendingPathComponent("BranchSpace", isDirectory: true)
            try FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
            store = try SQLiteStore(url: supportDirectory.appendingPathComponent("history.sqlite"))
            openFailureReason = nil
        } catch {
            store = nil
            openFailureReason = error.localizedDescription
        }
    }

    func receipts() throws -> [CleanupReceipt] {
        try requireStore().receipts()
    }

    func save(scan: ScanSnapshot) throws {
        try requireStore().save(scan: scan)
    }

    func save(receipt: CleanupReceipt) throws {
        try requireStore().save(receipt: receipt)
    }

    func save(manifest: CleanupManifest) throws {
        try requireStore().save(manifest: manifest)
    }

    func insertPlannedReceipt(_ receipt: CleanupReceipt) throws {
        try requireStore().insertPlannedReceipt(receipt)
    }

    func appendResult(receiptID: String, ordinal: Int, result: CandidateResult) throws {
        try requireStore().appendResult(receiptID: receiptID, ordinal: ordinal, result: result)
    }

    func finalizeReceipt(id: String, status: CleanupStatus, paths: [String], estimatedBytes: UInt64) throws {
        try requireStore().finalizeReceipt(id: id, status: status, paths: paths, estimatedBytes: estimatedBytes)
    }

    private func requireStore() throws -> SQLiteStore {
        guard let store else {
            throw PersistenceError.openFailed(openFailureReason ?? "unknown reason")
        }
        return store
    }
}
