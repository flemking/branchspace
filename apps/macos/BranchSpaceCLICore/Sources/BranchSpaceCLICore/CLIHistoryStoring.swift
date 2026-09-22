import Foundation
import BranchSpaceModels
import BranchSpacePersistence

/// The history-store operations the CLI commands use. A seam over `SQLiteStore` so tests can make any one of
/// these calls fail hermetically — for example to exercise a `finalizeReceipt` failure — without touching the
/// real database or reaching into SQLite internals.
public protocol CLIHistoryStoring: Sendable {
    func save(scan: ScanSnapshot) throws
    func insertPlannedReceipt(_ receipt: CleanupReceipt) throws
    func appendResult(receiptID: String, ordinal: Int, result: CandidateResult) throws
    func finalizeReceipt(id: String, status: CleanupStatus, paths: [String], estimatedBytes: UInt64) throws
    func save(manifest: CleanupManifest) throws
}

extension SQLiteStore: CLIHistoryStoring {}
