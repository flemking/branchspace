import Foundation
import Observation
import BranchSpaceModels
import BranchSpacePersistence

/// The app's handle on the local history database: it owns the loaded receipts and every save.
///
/// A plain synchronous main-actor wrapper around `SQLiteStore`, exactly as the calls ran before; it is
/// expected to move to a background actor later.
@MainActor
@Observable
final class HistoryStore {
    private(set) var receipts: [CleanupReceipt] = []

    private var store: SQLiteStore?

    init() {
        let supportDirectory = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appendingPathComponent("BranchSpace", isDirectory: true)
        if let supportDirectory {
            try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
            store = try? SQLiteStore(url: supportDirectory.appendingPathComponent("history.sqlite"))
            receipts = (try? store?.receipts()) ?? []
        }
    }

    func save(scan snapshot: ScanSnapshot) throws {
        try store?.save(scan: snapshot)
    }

    func save(receipt: CleanupReceipt) throws {
        try store?.save(receipt: receipt)
    }

    func save(manifest: CleanupManifest) throws {
        try store?.save(manifest: manifest)
    }

    /// Re-reads the receipts, keeping the current list when the read fails.
    func reloadReceipts() {
        receipts = (try? store?.receipts()) ?? receipts
    }
}
