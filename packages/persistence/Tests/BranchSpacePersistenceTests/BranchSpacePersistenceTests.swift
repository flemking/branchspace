import Foundation
import SQLite3
import Testing
@testable import BranchSpacePersistence
@testable import BranchSpaceModels

@Suite("Persistence")
struct BranchSpacePersistenceTests {
    @Test("history round trips through SQLite")
    func historyRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-history-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }

        let store = try SQLiteStore(url: url)
        let receipt = CleanupReceipt(
            id: "receipt-1",
            projectID: "project-1",
            mode: .trash,
            createdAt: Date(timeIntervalSince1970: 100),
            paths: ["/Projects/BranchSpace/node_modules"],
            estimatedBytes: 1_024,
            status: .completed,
            wakeCommand: "pnpm install --frozen-lockfile --ignore-scripts"
        )
        try store.save(receipt: receipt)

        let loaded = try store.receipts()
        #expect(loaded.count == 1)
        #expect(loaded.first?.id == "receipt-1")
        #expect(loaded.first?.wakeCommand?.contains("ignore-scripts") == true)
    }

    @Test("a tool-command receipt keeps its command, mode and freed bytes")
    func toolCommandReceiptRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-history-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }

        let store = try SQLiteStore(url: url)
        try store.save(receipt: CleanupReceipt(
            id: "devdata-1", projectID: "devdata:uv", mode: .toolCommand, createdAt: Date(timeIntervalSince1970: 200),
            paths: ["/Users/dev/.cache/uv"], estimatedBytes: 6_000_000_000, status: .completed, wakeCommand: nil,
            repositoryName: "uv cache", results: [CandidateResult(path: "/Users/dev/.cache/uv", outcome: .removed)],
            command: "uv cache prune"
        ))
        let loaded = try #require(try store.receipts().first)
        #expect(loaded.mode == .toolCommand)
        #expect(loaded.command == "uv cache prune")
        #expect(loaded.projectID == "devdata:uv")
        #expect(loaded.estimatedBytes == 6_000_000_000)
    }

    @Test("versioned lifecycle records round trip through SQLite")
    func lifecycleRecordsRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-lifecycle-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }

        let store = try SQLiteStore(url: url)
        let root = URL(fileURLWithPath: "/Projects/BranchSpace")
        try store.save(scan: ScanSnapshot(root: root, scannedAt: Date(timeIntervalSince1970: 10), projectCount: 2, repositoryCount: 1))
        try store.save(manifest: CleanupManifest(receiptID: "receipt-1", projectID: "project-1", createdAt: Date(timeIntervalSince1970: 11), paths: ["/Projects/BranchSpace/node_modules"]))
        try store.save(rule: SafetyRuleRecord(name: "Build outputs", generatedNames: ["dist"]))
        try store.save(schedule: ScanScheduleRecord(root: root, intervalSeconds: 86_400))
        try store.save(entitlement: OfflineEntitlementRecord(id: "license-1", payload: Data("signed".utf8)))

        #expect(try store.scans().first?.projectCount == 2)
        #expect(try store.manifests().first?.paths == ["/Projects/BranchSpace/node_modules"])
        #expect(try store.rules().first?.generatedNames == ["dist"])
        #expect(try store.schedules().first?.intervalSeconds == 86_400)
        #expect(try store.entitlements().first?.payload == Data("signed".utf8))
    }

    // MARK: - v3 open sequence

    @Test("fresh database opens at schema version 6 with WAL, 0600 permissions, and every table/column")
    func freshDatabaseOpensAtV3() throws {
        let url = temporaryDatabaseURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let store = try SQLiteStore(url: url)

        #expect(try rawSchemaVersion(url) == 6)

        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.uint16Value == 0o600)

        #expect(try rawJournalMode(url) == "wal")

        let receiptColumns = try rawColumnNames(url, table: "cleanup_receipts")
        #expect(receiptColumns.contains("repository_name"))
        #expect(receiptColumns.contains("branch_name"))
        #expect(try rawTableExists(url, table: "cleanup_results"))
        #expect(try rawTableExists(url, table: "scan_cache"))

        // Exercise the new tables end to end so a missing column/table fails loudly, not just via introspection.
        try store.insertPlannedReceipt(CleanupReceipt(
            id: "receipt-fresh",
            projectID: "project-1",
            mode: .trash,
            createdAt: Date(timeIntervalSince1970: 1),
            paths: [],
            estimatedBytes: 0,
            status: .planned,
            wakeCommand: nil,
            repositoryName: "BranchSpace",
            branchName: "main"
        ))
        try store.saveScanCache(root: URL(fileURLWithPath: "/Projects/BranchSpace"), version: 1, savedAt: Date(timeIntervalSince1970: 5), payload: Data("cache".utf8))
        #expect(try store.scanCache(root: URL(fileURLWithPath: "/Projects/BranchSpace"))?.payload == Data("cache".utf8))
    }

    @Test("Developer Data sizes round trip, oldest first, and sizes older than 30 days are forgotten")
    func devDataSizes() throws {
        let url = temporaryDatabaseURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = try SQLiteStore(url: url)
        let now = Date(timeIntervalSince1970: 100 * 86_400)

        try store.saveDevDataSizes(["npm": 1], at: now.addingTimeInterval(-40 * 86_400))
        try store.saveDevDataSizes(["npm": 2, "uv": 3], at: now.addingTimeInterval(-5 * 86_400))
        try store.saveDevDataSizes(["npm": 4], at: now)

        let all = try store.devDataSizes(since: .distantPast)
        #expect(all.map(\.bytes) == [2, 3, 4] || all.map(\.bytes) == [3, 2, 4], "the 40-day-old size is gone")
        #expect(try store.devDataSizes(since: now.addingTimeInterval(-86_400)).map(\.targetID) == ["npm"])
    }

    @Test("daily samples keep one value per series, key and day, and forget days older than 90")
    func dailySamples() throws {
        let url = temporaryDatabaseURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = try SQLiteStore(url: url)
        let today = Date(timeIntervalSince1970: 200 * 86_400)
        let day = { (offset: Int) in today.addingTimeInterval(Double(offset) * 86_400) }

        try store.saveDailySamples([DailySampleRecord(series: "free", day: day(-120), value: 1)])
        try store.saveDailySamples([DailySampleRecord(series: "free", day: day(-1), value: 50),
                                    DailySampleRecord(series: "app-used", key: "/Applications/A.app", day: day(-1), value: 7)])
        try store.saveDailySamples([DailySampleRecord(series: "free", day: today, value: 40),
                                    DailySampleRecord(series: "free", day: today, value: 42)])

        #expect(try store.dailySamples(series: "free", since: .distantPast).map(\.value) == [50, 42], "120-day-old gone, last write of a day wins")
        #expect(try store.dailySamples(series: "app-used", since: .distantPast).map(\.key) == ["/Applications/A.app"])
    }

    @Test("a hand-built v2 database upgrades in place to v3 with its receipt preserved")
    func v2DatabaseUpgradesToV3() throws {
        let url = temporaryDatabaseURL()
        defer { try? FileManager.default.removeItem(at: url) }

        try buildHandRolledV2Database(at: url, receiptID: "legacy-receipt")

        let store = try SQLiteStore(url: url)
        #expect(try rawSchemaVersion(url) == 6)

        let receipts = try store.receipts()
        #expect(receipts.count == 1)
        let receipt = try #require(receipts.first)
        #expect(receipt.id == "legacy-receipt")
        #expect(receipt.repositoryName == nil)
        #expect(receipt.branchName == nil)
        #expect(receipt.results.isEmpty)
    }

    @Test("concurrent stores on the same file write and read without errors under WAL")
    func concurrentStoresDoNotError() throws {
        let url = temporaryDatabaseURL()
        defer { try? FileManager.default.removeItem(at: url) }

        // Opening the first store performs the migration; both background stores then only write/read.
        _ = try SQLiteStore(url: url)

        let errorBox = ErrorBox()
        let iterations = 25
        let group = DispatchGroup()

        group.enter()
        DispatchQueue.global().async {
            defer { group.leave() }
            do {
                let writer = try SQLiteStore(url: url)
                for index in 0..<iterations {
                    try writer.save(receipt: CleanupReceipt(
                        id: "writer-a-\(index)",
                        projectID: "project-a",
                        mode: .trash,
                        createdAt: Date(timeIntervalSince1970: Double(index)),
                        paths: ["/Projects/A/node_modules"],
                        estimatedBytes: 10,
                        status: .completed,
                        wakeCommand: nil
                    ))
                }
            } catch {
                errorBox.record(error)
            }
        }

        group.enter()
        DispatchQueue.global().async {
            defer { group.leave() }
            do {
                let readerWriter = try SQLiteStore(url: url)
                for index in 0..<iterations {
                    try readerWriter.save(receipt: CleanupReceipt(
                        id: "writer-b-\(index)",
                        projectID: "project-b",
                        mode: .trash,
                        createdAt: Date(timeIntervalSince1970: Double(index)),
                        paths: ["/Projects/B/node_modules"],
                        estimatedBytes: 20,
                        status: .completed,
                        wakeCommand: nil
                    ))
                    _ = try readerWriter.receipts()
                }
            } catch {
                errorBox.record(error)
            }
        }

        group.wait()
        #expect(errorBox.errors.isEmpty)
    }

    @Test("two stores opening the same brand-new database file concurrently both succeed at version 3")
    func concurrentFreshOpensBothSucceed() throws {
        // Looped rather than a single shot: this exercises `enableWriteAheadLogging`'s SQLITE_BUSY retry
        // (PRAGMA journal_mode=WAL acquires its lock outside the busy handler that sqlite3_busy_timeout
        // installs for ordinary statements, so a fresh-file race can hit SQLITE_BUSY immediately). A single
        // iteration with 2 openers rarely reproduced the race in CI; this reliably did under load before
        // the fix and stays fast (well under a second) after it.
        for _ in 0..<20 {
            let url = temporaryDatabaseURL()
            defer { try? FileManager.default.removeItem(at: url) }
            // `url` does not exist yet: all opens race to create the file and run the v1→v3 migration DDL.

            let errorBox = ErrorBox()
            let group = DispatchGroup()

            for _ in 0..<4 {
                group.enter()
                DispatchQueue.global().async {
                    defer { group.leave() }
                    do {
                        _ = try SQLiteStore(url: url)
                    } catch {
                        errorBox.record(error)
                    }
                }
            }
            group.wait()

            #expect(errorBox.errors.isEmpty)
            #expect(try rawSchemaVersion(url) == 6)
        }
    }

    // MARK: - Receipt lifecycle

    @Test("receipt lifecycle: planned insert, appended results, and partial finalize round trip in order")
    func receiptLifecycleRoundTrip() throws {
        let url = temporaryDatabaseURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let store = try SQLiteStore(url: url)
        let planned = CleanupReceipt(
            id: "receipt-lifecycle",
            projectID: "project-1",
            mode: .trash,
            createdAt: Date(timeIntervalSince1970: 200),
            paths: ["/Projects/BranchSpace/node_modules", "/Projects/BranchSpace/dist"],
            estimatedBytes: 2_048,
            status: .planned,
            wakeCommand: nil,
            repositoryName: "BranchSpace",
            branchName: "feature/x"
        )
        try store.insertPlannedReceipt(planned)

        try store.appendResult(
            receiptID: "receipt-lifecycle",
            ordinal: 0,
            result: CandidateResult(
                path: "/Projects/BranchSpace/node_modules",
                outcome: .trashed(trashPath: "/Users/jb/.Trash/node_modules", device: 16_777_220, inode: 123_456)
            )
        )
        try store.appendResult(
            receiptID: "receipt-lifecycle",
            ordinal: 1,
            result: CandidateResult(
                path: "/Projects/BranchSpace/dist",
                outcome: .failed(message: "permission denied")
            )
        )
        try store.appendResult(
            receiptID: "receipt-lifecycle",
            ordinal: 2,
            result: CandidateResult(path: "/Projects/BranchSpace/build", outcome: .removed)
        )
        try store.appendResult(
            receiptID: "receipt-lifecycle",
            ordinal: 3,
            result: CandidateResult(path: "/Projects/BranchSpace/.turbo", outcome: .skipped(reason: "A process is using this project."))
        )

        let finalPaths = [
            "/Projects/BranchSpace/node_modules",
            "/Projects/BranchSpace/dist",
            "/Projects/BranchSpace/build"
        ]
        try store.finalizeReceipt(id: "receipt-lifecycle", status: .partial, paths: finalPaths, estimatedBytes: 4_096)

        let receipts = try store.receipts()
        #expect(receipts.count == 1)
        let receipt = try #require(receipts.first)
        #expect(receipt.status == .partial)
        #expect(receipt.repositoryName == "BranchSpace")
        #expect(receipt.branchName == "feature/x")
        #expect(receipt.paths == finalPaths)
        #expect(receipt.estimatedBytes == 4_096)
        #expect(receipt.results.count == 4)

        #expect(receipt.results[0].path == "/Projects/BranchSpace/node_modules")
        guard case .trashed(let trashPath, let device, let inode) = receipt.results[0].outcome else {
            Issue.record("expected trashed outcome")
            return
        }
        #expect(trashPath == "/Users/jb/.Trash/node_modules")
        #expect(device == 16_777_220)
        #expect(inode == 123_456)

        #expect(receipt.results[1].path == "/Projects/BranchSpace/dist")
        guard case .failed(let message) = receipt.results[1].outcome else {
            Issue.record("expected failed outcome")
            return
        }
        #expect(message == "permission denied")

        #expect(receipt.results[2].path == "/Projects/BranchSpace/build")
        guard case .removed = receipt.results[2].outcome else {
            Issue.record("expected removed outcome")
            return
        }

        #expect(receipt.results[3].path == "/Projects/BranchSpace/.turbo")
        guard case .skipped(let reason) = receipt.results[3].outcome else {
            Issue.record("expected skipped outcome")
            return
        }
        #expect(reason == "A process is using this project.")
    }

    @Test("a receipt's status update round-trips (.reverted) and keeps everything else")
    func receiptStatusUpdateRoundTrips() throws {
        let url = temporaryDatabaseURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let store = try SQLiteStore(url: url)
        let trashed = CandidateResult(path: "/Projects/BranchSpace/node_modules", outcome: .trashed(
            trashPath: "/Users/jb/.Trash/node_modules",
            device: 1,
            inode: 2
        ))
        try store.insertPlannedReceipt(CleanupReceipt(
            id: "receipt-revert",
            projectID: "project-1",
            mode: .trash,
            createdAt: Date(timeIntervalSince1970: 500),
            paths: [],
            estimatedBytes: 0,
            status: .planned,
            wakeCommand: nil,
            repositoryName: "BranchSpace",
            branchName: "main"
        ))
        try store.appendResult(receiptID: "receipt-revert", ordinal: 0, result: trashed)
        try store.finalizeReceipt(id: "receipt-revert", status: .completed, paths: [trashed.path], estimatedBytes: 2_048)

        try store.updateReceiptStatus(id: "receipt-revert", status: .reverted)

        let receipt = try #require(try store.receipts().first)
        #expect(receipt.status == .reverted)
        #expect(receipt.paths == [trashed.path])
        #expect(receipt.estimatedBytes == 2_048)
        #expect(receipt.results == [trashed])
        #expect(receipt.repositoryName == "BranchSpace")
        #expect(throws: (any Error).self) {
            try store.updateReceiptStatus(id: "no-such-receipt", status: .reverted)
        }
    }

    @Test("finalizeReceipt and appendResult throw for an unknown receipt id")
    func lifecycleThrowsForUnknownReceipt() throws {
        let url = temporaryDatabaseURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let store = try SQLiteStore(url: url)

        #expect(throws: (any Error).self) {
            try store.finalizeReceipt(id: "no-such-receipt", status: .completed, paths: [], estimatedBytes: 0)
        }
        #expect(throws: (any Error).self) {
            try store.appendResult(
                receiptID: "no-such-receipt",
                ordinal: 0,
                result: CandidateResult(path: "/x", outcome: .removed)
            )
        }
        #expect(try store.receipts().isEmpty)
    }

    @Test("insertPlannedReceipt never silently replaces an existing receipt, and a mid-sequence failure rolls back completely")
    func insertPlannedReceiptRollsBackOnConflict() throws {
        let url = temporaryDatabaseURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let store = try SQLiteStore(url: url)
        let original = CleanupReceipt(
            id: "dup-receipt",
            projectID: "project-1",
            mode: .trash,
            createdAt: Date(timeIntervalSince1970: 400),
            paths: ["/Projects/BranchSpace/node_modules"],
            estimatedBytes: 512,
            status: .planned,
            wakeCommand: nil,
            results: [CandidateResult(path: "/Projects/BranchSpace/node_modules", outcome: .removed)]
        )
        try store.insertPlannedReceipt(original)

        // The row write (a plain INSERT, which fails on conflict) happens after the results replace inside
        // the same transaction, so this exercises a genuine mid-sequence failure: the results table is
        // already mutated (old row deleted, new rows inserted) when the later statement fails, and the
        // whole transaction — including that earlier mutation — must roll back.
        let conflicting = CleanupReceipt(
            id: "dup-receipt",
            projectID: "project-1",
            mode: .trash,
            createdAt: Date(timeIntervalSince1970: 401),
            paths: ["/Projects/BranchSpace/dist"],
            estimatedBytes: 999,
            status: .planned,
            wakeCommand: nil,
            results: [
                CandidateResult(path: "/Projects/BranchSpace/dist", outcome: .removed),
                CandidateResult(path: "/Projects/BranchSpace/build", outcome: .removed)
            ]
        )
        #expect(throws: (any Error).self) {
            try store.insertPlannedReceipt(conflicting)
        }

        let receipts = try store.receipts()
        #expect(receipts.count == 1)
        let receipt = try #require(receipts.first)
        #expect(receipt.estimatedBytes == 512)
        #expect(receipt.paths == ["/Projects/BranchSpace/node_modules"])
        #expect(receipt.results.map(\.path) == ["/Projects/BranchSpace/node_modules"])
    }

    // MARK: - Scan cache

    @Test("scan cache saves and loads, and replacing the same root keeps one row")
    func scanCacheRoundTrip() throws {
        let url = temporaryDatabaseURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let store = try SQLiteStore(url: url)
        let root = URL(fileURLWithPath: "/Projects/BranchSpace")

        try store.saveScanCache(root: root, version: 1, savedAt: Date(timeIntervalSince1970: 300), payload: Data("first".utf8))
        let first = try store.scanCache(root: root)
        #expect(first?.version == 1)
        #expect(first?.payload == Data("first".utf8))

        try store.saveScanCache(root: root, version: 2, savedAt: Date(timeIntervalSince1970: 301), payload: Data("second".utf8))
        let second = try store.scanCache(root: root)
        #expect(second?.version == 2)
        #expect(second?.payload == Data("second".utf8))

        #expect(try rawRowCount(url, table: "scan_cache") == 1)
    }

    @Test("scan cache round-trips an empty payload without violating its NOT NULL column")
    func scanCacheRoundTripsEmptyPayload() throws {
        let url = temporaryDatabaseURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let store = try SQLiteStore(url: url)
        let root = URL(fileURLWithPath: "/Projects/Empty")

        try store.saveScanCache(root: root, version: 1, savedAt: Date(timeIntervalSince1970: 500), payload: Data())
        let loaded = try store.scanCache(root: root)
        #expect(loaded?.payload == Data())
        #expect(loaded?.version == 1)
    }

    // MARK: - Test helpers

    private func temporaryDatabaseURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-v3-\(UUID().uuidString).sqlite")
    }

    /// Builds a v2-shaped database directly with the SQLite C API, bypassing `SQLiteStore` entirely, so the
    /// upgrade test exercises a database that predates the v3 migration.
    private func buildHandRolledV2Database(at url: URL, receiptID: String) throws {
        var database: OpaquePointer?
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            throw PersistenceError.openFailed("could not create v2 fixture database")
        }
        defer { sqlite3_close(database) }

        try rawExec(database, """
        CREATE TABLE IF NOT EXISTS schema_version (version INTEGER NOT NULL);
        INSERT INTO schema_version (version) VALUES (2);
        CREATE TABLE IF NOT EXISTS cleanup_receipts (
            id TEXT PRIMARY KEY,
            project_id TEXT NOT NULL,
            mode TEXT NOT NULL,
            created_at REAL NOT NULL,
            paths_json TEXT NOT NULL,
            estimated_bytes INTEGER NOT NULL,
            status TEXT NOT NULL,
            wake_command TEXT
        );
        CREATE TABLE IF NOT EXISTS scans (
            id TEXT PRIMARY KEY,
            root TEXT NOT NULL,
            scanned_at REAL NOT NULL,
            project_count INTEGER NOT NULL,
            repository_count INTEGER NOT NULL,
            payload TEXT
        );
        CREATE TABLE IF NOT EXISTS cleanup_manifests (
            id TEXT PRIMARY KEY,
            receipt_id TEXT NOT NULL,
            project_id TEXT NOT NULL,
            created_at REAL NOT NULL,
            paths_json TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS safety_rules (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            generated_names_json TEXT NOT NULL,
            created_at REAL NOT NULL,
            enabled INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS scan_schedules (
            id TEXT PRIMARY KEY,
            root TEXT NOT NULL,
            interval_seconds INTEGER NOT NULL,
            enabled INTEGER NOT NULL,
            created_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS offline_entitlements (
            id TEXT PRIMARY KEY,
            payload TEXT NOT NULL,
            verified_at REAL NOT NULL
        );
        INSERT INTO cleanup_receipts (id, project_id, mode, created_at, paths_json, estimated_bytes, status, wake_command)
        VALUES ('\(receiptID)', 'project-1', 'trash', 100.0, '["/Projects/BranchSpace/node_modules"]', 1024, 'completed', NULL);
        """)
    }

    private func rawExec(_ database: OpaquePointer?, _ sql: String) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(database, sql, nil, nil, &errorMessage) == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? "unknown error"
            sqlite3_free(errorMessage)
            throw PersistenceError.statementFailed(message)
        }
    }

    private func rawSchemaVersion(_ url: URL) throws -> Int {
        try withRawConnection(url) { database in
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            sqlite3_prepare_v2(database, "SELECT version FROM schema_version LIMIT 1", -1, &statement, nil)
            guard sqlite3_step(statement) == SQLITE_ROW else { throw PersistenceError.statementFailed("no schema_version row") }
            return Int(sqlite3_column_int(statement, 0))
        }
    }

    private func rawJournalMode(_ url: URL) throws -> String {
        try withRawConnection(url) { database in
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            sqlite3_prepare_v2(database, "PRAGMA journal_mode;", -1, &statement, nil)
            guard sqlite3_step(statement) == SQLITE_ROW else { throw PersistenceError.statementFailed("no journal_mode result") }
            return String(cString: sqlite3_column_text(statement, 0))
        }
    }

    private func rawColumnNames(_ url: URL, table: String) throws -> Set<String> {
        try withRawConnection(url) { database in
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            sqlite3_prepare_v2(database, "PRAGMA table_info(\(table));", -1, &statement, nil)
            var names: Set<String> = []
            while sqlite3_step(statement) == SQLITE_ROW {
                names.insert(String(cString: sqlite3_column_text(statement, 1)))
            }
            return names
        }
    }

    private func rawTableExists(_ url: URL, table: String) throws -> Bool {
        try withRawConnection(url) { database in
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            sqlite3_prepare_v2(database, "SELECT name FROM sqlite_master WHERE type='table' AND name = ?;", -1, &statement, nil)
            sqlite3_bind_text(statement, 1, table, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            return sqlite3_step(statement) == SQLITE_ROW
        }
    }

    private func rawRowCount(_ url: URL, table: String) throws -> Int {
        try withRawConnection(url) { database in
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            sqlite3_prepare_v2(database, "SELECT COUNT(*) FROM \(table);", -1, &statement, nil)
            guard sqlite3_step(statement) == SQLITE_ROW else { throw PersistenceError.statementFailed("no count result") }
            return Int(sqlite3_column_int(statement, 0))
        }
    }

    private func withRawConnection<T>(_ url: URL, _ body: (OpaquePointer?) throws -> T) throws -> T {
        var database: OpaquePointer?
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw PersistenceError.openFailed("could not open fixture database for inspection")
        }
        defer { sqlite3_close(database) }
        return try body(database)
    }
}

/// A lock-protected error collector for the concurrency test's background queues.
private final class ErrorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Error] = []

    var errors: [Error] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(_ error: Error) {
        lock.lock()
        storage.append(error)
        lock.unlock()
    }
}
