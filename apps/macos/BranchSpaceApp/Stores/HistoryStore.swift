import Foundation
import Observation
import BranchSpaceModels
import BranchSpacePersistence
import ScannerCore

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
        await database.openFailureReason()
    }

    func save(scan snapshot: ScanSnapshot) async throws {
        try await database.save(scan: snapshot)
    }

    // MARK: - Scan cache
    //
    // Encoding and decoding happen on the database actor too, so a large result never costs the main actor.

    /// Saves `result` as the cached scan for its root, replacing the previous one.
    func saveScanCache(_ result: ScanResult, savedAt: Date) async throws {
        try await database.saveScanCache(result, savedAt: savedAt)
    }

    /// The cached scan for `root`, or nil when there is none, it can't be read, or it has another format version.
    func cachedScan(root: URL) async -> CachedScan? {
        await database.cachedScan(root: root)
    }

    func save(manifest: CleanupManifest) async throws {
        try await database.save(manifest: manifest)
    }

    /// Records Developer Data sizes after a scan, for "what grew".
    func saveDevDataSizes(_ sizes: [String: UInt64], at date: Date) async throws {
        try await database.saveDevDataSizes(sizes, at: date)
    }

    func devDataSizes(since date: Date) async -> [DevDataSizeRecord] {
        (try? await database.devDataSizes(since: date)) ?? []
    }

    /// Daily histories (free space, Docker build cache, app launches), kept 90 days.
    func saveDailySamples(_ samples: [DailySampleRecord]) async {
        try? await database.saveDailySamples(samples)
    }

    func dailySamples(series: String, since date: Date) async -> [DailySampleRecord] {
        (try? await database.dailySamples(series: series, since: date)) ?? []
    }

    // MARK: - Receipt lifecycle
    //
    // Cleanup records a planned receipt before any file operation, appends each result as it happens,
    // then finalizes the receipt.

    func insertPlannedReceipt(_ receipt: CleanupReceipt) async throws {
        try await database.insertPlannedReceipt(receipt)
    }

    func appendResult(receiptID: String, ordinal: Int, result: CandidateResult) async throws {
        try await database.appendResult(receiptID: receiptID, ordinal: ordinal, result: result)
    }

    func finalizeReceipt(id: String, status: CleanupStatus, paths: [String], estimatedBytes: UInt64) async throws {
        try await database.finalizeReceipt(id: id, status: status, paths: paths, estimatedBytes: estimatedBytes)
    }

    /// Changes a receipt's status, e.g. to `.reverted` after Put Back.
    func updateReceiptStatus(id: String, status: CleanupStatus) async throws {
        try await database.updateReceiptStatus(id: id, status: status)
    }

    /// Re-reads the receipts, keeping the current list when the read fails.
    func reloadReceipts() async {
        if let loaded = try? await database.receipts() {
            receipts = loaded
        }
    }
}

/// Owns the `SQLiteStore` and runs every SQLite call on its own executor, off the main actor.
///
/// The store is opened lazily, from an actor-isolated method rather than from `init`: a plain (non-`async`)
/// actor initializer runs synchronously on whatever executor constructs it — for `HistoryStore`, that is
/// the main actor, since `private let database = HistoryDatabase()` runs as part of `HistoryStore`'s own
/// `@MainActor` initialization. Opening the database there would put `sqlite3_open_v2`, the permissions
/// chmod, the WAL switch, and the `BEGIN IMMEDIATE` migration transaction (which can block for up to the
/// 5s busy timeout behind a concurrent writer, e.g. the CLI) on the main thread. Deferring all of that
/// into `openIfNeeded()`, only ever reached by `await`ing an actor-isolated method, guarantees it runs on
/// `HistoryDatabase`'s own executor instead.
private actor HistoryDatabase {
    private enum OpenOutcome {
        case store(SQLiteStore)
        case failure(String)
    }

    private var openOutcome: OpenOutcome?

    /// Opens the store on first use and caches the outcome. Since nothing in here suspends (no `await`),
    /// this method runs to completion atomically with respect to other calls on this actor: two callers
    /// racing to open the database can't interleave and open it twice.
    private func openIfNeeded() -> OpenOutcome {
        if let openOutcome { return openOutcome }

        // Canary for the main-actor bug this type fixes: `openIfNeeded()` only ever runs here, reached by
        // `await`ing an actor-isolated method, so it must never run on the main thread/queue. The app turns this
        // check on at launch in DEBUG builds; release builds skip it.
        ThreadDiagnostics.assertOffMain("HistoryDatabase.openIfNeeded")

        let outcome: OpenOutcome
        do {
            let supportDirectory = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            ).appendingPathComponent("BranchSpace", isDirectory: true)
            try FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
            let store = try SQLiteStore(url: supportDirectory.appendingPathComponent("history.sqlite"))
            outcome = .store(store)
        } catch {
            outcome = .failure(error.localizedDescription)
        }
        openOutcome = outcome
        return outcome
    }

    func openFailureReason() -> String? {
        switch openIfNeeded() {
        case .store: return nil
        case .failure(let reason): return reason
        }
    }

    func receipts() throws -> [CleanupReceipt] {
        try requireStore().receipts()
    }

    func save(scan: ScanSnapshot) throws {
        try requireStore().save(scan: scan)
    }

    func save(manifest: CleanupManifest) throws {
        try requireStore().save(manifest: manifest)
    }

    func saveDevDataSizes(_ sizes: [String: UInt64], at date: Date) throws {
        try requireStore().saveDevDataSizes(sizes, at: date)
    }

    func devDataSizes(since date: Date) throws -> [DevDataSizeRecord] {
        try requireStore().devDataSizes(since: date)
    }

    func saveDailySamples(_ samples: [DailySampleRecord]) throws {
        try requireStore().saveDailySamples(samples)
    }

    func dailySamples(series: String, since date: Date) throws -> [DailySampleRecord] {
        try requireStore().dailySamples(series: series, since: date)
    }

    func saveScanCache(_ result: ScanResult, savedAt: Date) throws {
        let payload = try ScanCacheCodec.encode(result)
        try requireStore().saveScanCache(root: result.root, version: ScanCacheCodec.version, savedAt: savedAt, payload: payload)
    }

    func cachedScan(root: URL) -> CachedScan? {
        guard let record = try? requireStore().scanCache(root: root) else { return nil }
        return ScanCacheCodec.decode(record)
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

    func updateReceiptStatus(id: String, status: CleanupStatus) throws {
        try requireStore().updateReceiptStatus(id: id, status: status)
    }

    private func requireStore() throws -> SQLiteStore {
        switch openIfNeeded() {
        case .store(let store): return store
        case .failure(let reason): throw PersistenceError.openFailed(reason)
        }
    }
}
