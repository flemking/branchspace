import Foundation
import SQLite3
import BranchSpaceModels

public enum PersistenceError: Error, LocalizedError, Sendable {
    case openFailed(String)
    case statementFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let message): return "Could not open BranchSpace storage: \(message)"
        case .statementFailed(let message): return "BranchSpace storage operation failed: \(message)"
        }
    }
}

/// Internal signal that a single-shot lock acquisition (one the busy handler doesn't cover) returned
/// `SQLITE_BUSY`, so the caller can retry it itself. Never escapes `SQLiteStore`.
private struct SQLiteBusyError: Error {
    let message: String
}

public final class SQLiteStore: @unchecked Sendable {
    private var database: OpaquePointer?

    public init(url: URL) throws {
        if sqlite3_open_v2(url.path, &database, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            let message = database.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            sqlite3_close(database)
            database = nil
            throw PersistenceError.openFailed(message)
        }

        // Order matters from here on: busy timeout before WAL (so the WAL switch itself can wait out a
        // concurrent writer instead of failing), permissions before WAL (so the `-wal`/`-shm` files SQLite
        // creates when it switches modes inherit 0600 instead of the process umask).
        guard sqlite3_busy_timeout(database, 5_000) == SQLITE_OK else {
            throw statementError()
        }

        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            throw PersistenceError.openFailed("could not set storage file permissions to 0600: \(error.localizedDescription)")
        }

        try enableWriteAheadLogging()
        try migrate()
    }

    deinit {
        if let database { sqlite3_close(database) }
    }

    public func save(receipt: CleanupReceipt) throws {
        ThreadDiagnostics.assertOffMain("SQLiteStore.save")
        try writeReceipt(receipt, allowReplacingExisting: true)
    }

    public func receipts() throws -> [CleanupReceipt] {
        ThreadDiagnostics.assertOffMain("SQLiteStore.receipts")
        var statement: OpaquePointer?
        try prepare("""
        SELECT id, project_id, mode, created_at, paths_json, estimated_bytes, status, wake_command, repository_name, branch_name, command
        FROM cleanup_receipts ORDER BY created_at DESC
        """, statement: &statement)
        defer { sqlite3_finalize(statement) }

        var values: [CleanupReceipt] = []
        var stepResult = sqlite3_step(statement)
        while stepResult == SQLITE_ROW {
            let id = string(column: 0, statement: statement)
            let projectID = string(column: 1, statement: statement)
            let mode = CleanupMode(rawValue: string(column: 2, statement: statement)) ?? .trash
            let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 3))
            let pathsJSON = string(column: 4, statement: statement)
            let paths = try decodeStrict([String].self, from: pathsJSON, context: "cleanup_receipts.paths_json for row \(id)")
            let estimatedBytes = UInt64(max(0, sqlite3_column_int64(statement, 5)))
            let status = CleanupStatus(rawValue: string(column: 6, statement: statement)) ?? .failed
            let wakeCommand = optionalString(column: 7, statement: statement)
            let repositoryName = optionalString(column: 8, statement: statement)
            let branchName = optionalString(column: 9, statement: statement)
            let command = optionalString(column: 10, statement: statement)
            let results = try results(forReceiptID: id)
            values.append(CleanupReceipt(
                id: id,
                projectID: projectID,
                mode: mode,
                createdAt: createdAt,
                paths: paths,
                estimatedBytes: estimatedBytes,
                status: status,
                wakeCommand: wakeCommand,
                repositoryName: repositoryName,
                branchName: branchName,
                results: results,
                command: command
            ))
            stepResult = sqlite3_step(statement)
        }
        guard stepResult == SQLITE_DONE else { throw statementError() }
        return values
    }

    // MARK: - Receipt lifecycle

    /// Records a receipt before anything is trashed: names and results as given (normally empty), status
    /// as given by the caller (normally `.planned`). Fails if a receipt with this id already exists,
    /// rather than silently replacing it.
    public func insertPlannedReceipt(_ receipt: CleanupReceipt) throws {
        ThreadDiagnostics.assertOffMain("SQLiteStore.insertPlannedReceipt")
        try writeReceipt(receipt, allowReplacingExisting: false)
    }

    /// Records the outcome of one candidate. Idempotent per `(receiptID, ordinal)`: appending the same
    /// ordinal again replaces that row. Fails if `receiptID` doesn't name an existing receipt.
    public func appendResult(receiptID: String, ordinal: Int, result: CandidateResult) throws {
        ThreadDiagnostics.assertOffMain("SQLiteStore.appendResult")
        try inTransaction {
            guard try receiptExists(receiptID) else {
                throw PersistenceError.statementFailed("cannot append a result for unknown receipt \(receiptID)")
            }
            try insertResultRow(receiptID: receiptID, ordinal: ordinal, result: result)
        }
    }

    /// Updates a receipt's final status, paths, and estimated bytes once execution has finished (fully,
    /// partially, or not at all). Leaves names and recorded results untouched. Fails if `id` doesn't name
    /// an existing receipt.
    public func finalizeReceipt(id: String, status: CleanupStatus, paths: [String], estimatedBytes: UInt64) throws {
        ThreadDiagnostics.assertOffMain("SQLiteStore.finalizeReceipt")
        let sql = """
        UPDATE cleanup_receipts
        SET status = ?, paths_json = ?, estimated_bytes = ?
        WHERE id = ?
        """
        var statement: OpaquePointer?
        try prepare(sql, statement: &statement)
        defer { sqlite3_finalize(statement) }
        bind(text: status.rawValue, at: 1, statement: statement)
        bind(text: try encoded(paths), at: 2, statement: statement)
        sqlite3_bind_int64(statement, 3, sqlite3_int64(estimatedBytes))
        bind(text: id, at: 4, statement: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
        guard sqlite3_changes(database) > 0 else {
            throw PersistenceError.statementFailed("cannot finalize unknown receipt \(id)")
        }
    }

    /// Changes only a receipt's status — for example to `.reverted` once its trashed items were put back. Fails if
    /// `id` doesn't name an existing receipt.
    public func updateReceiptStatus(id: String, status: CleanupStatus) throws {
        ThreadDiagnostics.assertOffMain("SQLiteStore.updateReceiptStatus")
        var statement: OpaquePointer?
        try prepare("UPDATE cleanup_receipts SET status = ? WHERE id = ?", statement: &statement)
        defer { sqlite3_finalize(statement) }
        bind(text: status.rawValue, at: 1, statement: statement)
        bind(text: id, at: 2, statement: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
        guard sqlite3_changes(database) > 0 else {
            throw PersistenceError.statementFailed("cannot update the status of unknown receipt \(id)")
        }
    }

    // MARK: - Scan cache

    /// Saves (or replaces) the cached scan payload for a root, keyed by its standardized path.
    public func saveScanCache(root: URL, version: Int, savedAt: Date, payload: Data) throws {
        ThreadDiagnostics.assertOffMain("SQLiteStore.saveScanCache")
        let sql = "INSERT OR REPLACE INTO scan_cache (root, version, saved_at, payload) VALUES (?, ?, ?, ?)"
        var statement: OpaquePointer?
        try prepare(sql, statement: &statement)
        defer { sqlite3_finalize(statement) }
        bind(text: standardizedPath(root), at: 1, statement: statement)
        sqlite3_bind_int64(statement, 2, Int64(version))
        sqlite3_bind_double(statement, 3, savedAt.timeIntervalSince1970)
        // An empty `Data`'s `withUnsafeBytes` buffer has a nil `baseAddress`, and `sqlite3_bind_blob` with
        // a nil pointer binds SQL NULL regardless of length — which would violate `payload`'s NOT NULL.
        // `sqlite3_bind_zeroblob` reliably binds a real zero-length BLOB instead.
        let bindResult: Int32
        if payload.isEmpty {
            bindResult = sqlite3_bind_zeroblob(statement, 4, 0)
        } else {
            bindResult = payload.withUnsafeBytes { buffer in
                sqlite3_bind_blob(statement, 4, buffer.baseAddress, Int32(buffer.count), SQLITE_TRANSIENT)
            }
        }
        guard bindResult == SQLITE_OK else { throw statementError() }
        guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
    }

    public func scanCache(root: URL) throws -> ScanCacheRecord? {
        ThreadDiagnostics.assertOffMain("SQLiteStore.scanCache")
        var statement: OpaquePointer?
        try prepare("SELECT root, version, saved_at, payload FROM scan_cache WHERE root = ?", statement: &statement)
        defer { sqlite3_finalize(statement) }
        bind(text: standardizedPath(root), at: 1, statement: statement)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }

        let rootPath = string(column: 0, statement: statement)
        let version = Int(sqlite3_column_int64(statement, 1))
        let savedAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 2))
        let byteCount = Int(sqlite3_column_bytes(statement, 3))
        let payload: Data
        if let blobPointer = sqlite3_column_blob(statement, 3) {
            payload = Data(bytes: blobPointer, count: byteCount)
        } else {
            payload = Data()
        }
        return ScanCacheRecord(root: URL(fileURLWithPath: rootPath), version: version, savedAt: savedAt, payload: payload)
    }

    // MARK: - Developer Data sizes

    /// Records each target's size at `measuredAt`, and forgets sizes older than `keeping`.
    public func saveDevDataSizes(_ sizes: [String: UInt64], at measuredAt: Date, keeping: TimeInterval = 30 * 86_400) throws {
        ThreadDiagnostics.assertOffMain("SQLiteStore.saveDevDataSizes")
        try inTransaction {
            var statement: OpaquePointer?
            try prepare("INSERT OR REPLACE INTO devdata_sizes (target_id, measured_at, bytes) VALUES (?, ?, ?)", statement: &statement)
            defer { sqlite3_finalize(statement) }
            for (id, bytes) in sizes {
                sqlite3_reset(statement)
                bind(text: id, at: 1, statement: statement)
                sqlite3_bind_double(statement, 2, measuredAt.timeIntervalSince1970)
                sqlite3_bind_int64(statement, 3, Int64(clamping: bytes))
                guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
            }
            var prune: OpaquePointer?
            try prepare("DELETE FROM devdata_sizes WHERE measured_at < ?", statement: &prune)
            defer { sqlite3_finalize(prune) }
            sqlite3_bind_double(prune, 1, measuredAt.timeIntervalSince1970 - keeping)
            guard sqlite3_step(prune) == SQLITE_DONE else { throw statementError() }
        }
    }

    /// Sizes recorded since `date`, oldest first.
    public func devDataSizes(since date: Date) throws -> [DevDataSizeRecord] {
        ThreadDiagnostics.assertOffMain("SQLiteStore.devDataSizes")
        var statement: OpaquePointer?
        try prepare("SELECT target_id, measured_at, bytes FROM devdata_sizes WHERE measured_at >= ? ORDER BY measured_at", statement: &statement)
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, date.timeIntervalSince1970)
        var values: [DevDataSizeRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            values.append(DevDataSizeRecord(
                targetID: string(column: 0, statement: statement),
                measuredAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                bytes: UInt64(max(0, sqlite3_column_int64(statement, 2)))
            ))
        }
        return values
    }

    // MARK: - Daily samples

    /// Records one value per series, key and day (the latest write of a day wins), and forgets days older than
    /// `keepingDays`. One table serves every daily history: free space, Docker build cache, app launches.
    public func saveDailySamples(_ samples: [DailySampleRecord], keepingDays: Int = 90) throws {
        ThreadDiagnostics.assertOffMain("SQLiteStore.saveDailySamples")
        guard let newest = samples.map(\.day).max() else { return }
        try inTransaction {
            var statement: OpaquePointer?
            try prepare("INSERT OR REPLACE INTO daily_samples (series, key, day, value) VALUES (?, ?, ?, ?)", statement: &statement)
            defer { sqlite3_finalize(statement) }
            for sample in samples {
                sqlite3_reset(statement)
                bind(text: sample.series, at: 1, statement: statement)
                bind(text: sample.key, at: 2, statement: statement)
                sqlite3_bind_double(statement, 3, sample.day.timeIntervalSince1970)
                sqlite3_bind_int64(statement, 4, sample.value)
                guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
            }
            var prune: OpaquePointer?
            try prepare("DELETE FROM daily_samples WHERE day < ?", statement: &prune)
            defer { sqlite3_finalize(prune) }
            sqlite3_bind_double(prune, 1, newest.timeIntervalSince1970 - Double(keepingDays) * 86_400)
            guard sqlite3_step(prune) == SQLITE_DONE else { throw statementError() }
        }
    }

    /// Samples of one series since `date`, oldest first.
    public func dailySamples(series: String, since date: Date) throws -> [DailySampleRecord] {
        ThreadDiagnostics.assertOffMain("SQLiteStore.dailySamples")
        var statement: OpaquePointer?
        try prepare("SELECT key, day, value FROM daily_samples WHERE series = ? AND day >= ? ORDER BY day", statement: &statement)
        defer { sqlite3_finalize(statement) }
        bind(text: series, at: 1, statement: statement)
        sqlite3_bind_double(statement, 2, date.timeIntervalSince1970)
        var values: [DailySampleRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            values.append(DailySampleRecord(
                series: series,
                key: string(column: 0, statement: statement),
                day: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                value: sqlite3_column_int64(statement, 2)))
        }
        return values
    }

    public func save(scan: ScanSnapshot) throws {
        ThreadDiagnostics.assertOffMain("SQLiteStore.save")
        let sql = """
        INSERT OR REPLACE INTO scans
        (id, root, scanned_at, project_count, repository_count, payload)
        VALUES (?, ?, ?, ?, ?, ?)
        """
        var statement: OpaquePointer?
        try prepare(sql, statement: &statement)
        defer { sqlite3_finalize(statement) }
        bind(text: scan.id, at: 1, statement: statement)
        bind(text: scan.root.path, at: 2, statement: statement)
        sqlite3_bind_double(statement, 3, scan.scannedAt.timeIntervalSince1970)
        sqlite3_bind_int(statement, 4, Int32(scan.projectCount))
        sqlite3_bind_int(statement, 5, Int32(scan.repositoryCount))
        if let payload = scan.payload {
            bind(text: payload.base64EncodedString(), at: 6, statement: statement)
        } else {
            sqlite3_bind_null(statement, 6)
        }
        guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
    }

    public func scans() throws -> [ScanSnapshot] {
        ThreadDiagnostics.assertOffMain("SQLiteStore.scans")
        var statement: OpaquePointer?
        try prepare("SELECT id, root, scanned_at, project_count, repository_count, payload FROM scans ORDER BY scanned_at DESC", statement: &statement)
        defer { sqlite3_finalize(statement) }

        var values: [ScanSnapshot] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let payload: Data? = sqlite3_column_type(statement, 5) == SQLITE_NULL
                ? nil
                : Data(base64Encoded: string(column: 5, statement: statement))
            values.append(ScanSnapshot(
                id: string(column: 0, statement: statement),
                root: URL(fileURLWithPath: string(column: 1, statement: statement)),
                scannedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 2)),
                projectCount: Int(sqlite3_column_int(statement, 3)),
                repositoryCount: Int(sqlite3_column_int(statement, 4)),
                payload: payload
            ))
        }
        return values
    }

    public func save(manifest: CleanupManifest) throws {
        ThreadDiagnostics.assertOffMain("SQLiteStore.save")
        let sql = """
        INSERT OR REPLACE INTO cleanup_manifests
        (id, receipt_id, project_id, created_at, paths_json)
        VALUES (?, ?, ?, ?, ?)
        """
        var statement: OpaquePointer?
        try prepare(sql, statement: &statement)
        defer { sqlite3_finalize(statement) }
        bind(text: manifest.id, at: 1, statement: statement)
        bind(text: manifest.receiptID, at: 2, statement: statement)
        bind(text: manifest.projectID, at: 3, statement: statement)
        sqlite3_bind_double(statement, 4, manifest.createdAt.timeIntervalSince1970)
        bind(text: try encoded(manifest.paths), at: 5, statement: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
    }

    public func manifests() throws -> [CleanupManifest] {
        ThreadDiagnostics.assertOffMain("SQLiteStore.manifests")
        var statement: OpaquePointer?
        try prepare("SELECT id, receipt_id, project_id, created_at, paths_json FROM cleanup_manifests ORDER BY created_at DESC", statement: &statement)
        defer { sqlite3_finalize(statement) }

        var values: [CleanupManifest] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let paths = decoded([String].self, from: string(column: 4, statement: statement)) ?? []
            values.append(CleanupManifest(
                id: string(column: 0, statement: statement),
                receiptID: string(column: 1, statement: statement),
                projectID: string(column: 2, statement: statement),
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 3)),
                paths: paths
            ))
        }
        return values
    }

    public func save(rule: SafetyRuleRecord) throws {
        ThreadDiagnostics.assertOffMain("SQLiteStore.save")
        let sql = """
        INSERT OR REPLACE INTO safety_rules
        (id, name, generated_names_json, created_at, enabled)
        VALUES (?, ?, ?, ?, ?)
        """
        var statement: OpaquePointer?
        try prepare(sql, statement: &statement)
        defer { sqlite3_finalize(statement) }
        bind(text: rule.id, at: 1, statement: statement)
        bind(text: rule.name, at: 2, statement: statement)
        bind(text: try encoded(rule.generatedNames), at: 3, statement: statement)
        sqlite3_bind_double(statement, 4, rule.createdAt.timeIntervalSince1970)
        sqlite3_bind_int(statement, 5, rule.enabled ? 1 : 0)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
    }

    public func rules() throws -> [SafetyRuleRecord] {
        ThreadDiagnostics.assertOffMain("SQLiteStore.rules")
        var statement: OpaquePointer?
        try prepare("SELECT id, name, generated_names_json, created_at, enabled FROM safety_rules ORDER BY created_at DESC", statement: &statement)
        defer { sqlite3_finalize(statement) }

        var values: [SafetyRuleRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            values.append(SafetyRuleRecord(
                id: string(column: 0, statement: statement),
                name: string(column: 1, statement: statement),
                generatedNames: decoded([String].self, from: string(column: 2, statement: statement)) ?? [],
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 3)),
                enabled: sqlite3_column_int(statement, 4) != 0
            ))
        }
        return values
    }

    public func save(schedule: ScanScheduleRecord) throws {
        ThreadDiagnostics.assertOffMain("SQLiteStore.save")
        let sql = """
        INSERT OR REPLACE INTO scan_schedules
        (id, root, interval_seconds, enabled, created_at)
        VALUES (?, ?, ?, ?, ?)
        """
        var statement: OpaquePointer?
        try prepare(sql, statement: &statement)
        defer { sqlite3_finalize(statement) }
        bind(text: schedule.id, at: 1, statement: statement)
        bind(text: schedule.root.path, at: 2, statement: statement)
        sqlite3_bind_int(statement, 3, Int32(schedule.intervalSeconds))
        sqlite3_bind_int(statement, 4, schedule.enabled ? 1 : 0)
        sqlite3_bind_double(statement, 5, schedule.createdAt.timeIntervalSince1970)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
    }

    public func schedules() throws -> [ScanScheduleRecord] {
        ThreadDiagnostics.assertOffMain("SQLiteStore.schedules")
        var statement: OpaquePointer?
        try prepare("SELECT id, root, interval_seconds, enabled, created_at FROM scan_schedules ORDER BY created_at DESC", statement: &statement)
        defer { sqlite3_finalize(statement) }

        var values: [ScanScheduleRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            values.append(ScanScheduleRecord(
                id: string(column: 0, statement: statement),
                root: URL(fileURLWithPath: string(column: 1, statement: statement)),
                intervalSeconds: Int(sqlite3_column_int(statement, 2)),
                enabled: sqlite3_column_int(statement, 3) != 0,
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 4))
            ))
        }
        return values
    }

    public func save(entitlement: OfflineEntitlementRecord) throws {
        ThreadDiagnostics.assertOffMain("SQLiteStore.save")
        let sql = """
        INSERT OR REPLACE INTO offline_entitlements
        (id, payload, verified_at)
        VALUES (?, ?, ?)
        """
        var statement: OpaquePointer?
        try prepare(sql, statement: &statement)
        defer { sqlite3_finalize(statement) }
        bind(text: entitlement.id, at: 1, statement: statement)
        bind(text: entitlement.payload.base64EncodedString(), at: 2, statement: statement)
        sqlite3_bind_double(statement, 3, entitlement.verifiedAt.timeIntervalSince1970)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
    }

    public func entitlements() throws -> [OfflineEntitlementRecord] {
        ThreadDiagnostics.assertOffMain("SQLiteStore.entitlements")
        var statement: OpaquePointer?
        try prepare("SELECT id, payload, verified_at FROM offline_entitlements ORDER BY verified_at DESC", statement: &statement)
        defer { sqlite3_finalize(statement) }

        var values: [OfflineEntitlementRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let payload = Data(base64Encoded: string(column: 1, statement: statement)) else { continue }
            values.append(OfflineEntitlementRecord(
                id: string(column: 0, statement: statement),
                payload: payload,
                verifiedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 2))
            ))
        }
        return values
    }

    // MARK: - Open sequence

    /// `PRAGMA journal_mode=WAL` has to acquire an exclusive lock to convert the journal, and — unlike
    /// ordinary statement execution — that lock attempt is a single shot: it does not go through the
    /// busy-handler retry loop that `sqlite3_busy_timeout` installs, so it can return `SQLITE_BUSY`
    /// ("database is locked") immediately even though the timeout is already set, whenever another
    /// connection is mid-open on the same brand-new file (the exact race a first launch of the app and the
    /// CLI can hit). Confirmed by instrumenting every step of the open sequence and looping the concurrent-
    /// open scenario under load: 100% of the reproduced failures were `SQLITE_BUSY` from this one PRAGMA,
    /// never the chmod, `CREATE TABLE schema_version`, or the `BEGIN IMMEDIATE` migration transaction (all
    /// ordinary statements, which the busy handler already covers). So this retries the PRAGMA itself with
    /// a short bounded backoff, budgeted to roughly the same 5s window as the busy timeout.
    private func enableWriteAheadLogging() throws {
        let deadline = Date().addingTimeInterval(5.0)
        var attempt = 0
        while true {
            do {
                try attemptEnableWriteAheadLogging()
                return
            } catch let busy as SQLiteBusyError {
                guard Date() < deadline else {
                    throw PersistenceError.openFailed("could not switch storage to WAL journal mode: \(busy.message)")
                }
                attempt += 1
                // Short, capped backoff: fast enough that a handful of retries fit comfortably inside the
                // 5s budget, with a little growth so repeated contention doesn't hammer the lock.
                Thread.sleep(forTimeInterval: min(0.01 * Double(attempt), 0.1))
            }
        }
    }

    private func attemptEnableWriteAheadLogging() throws {
        var statement: OpaquePointer?
        let prepareResult = sqlite3_prepare_v2(database, "PRAGMA journal_mode=WAL;", -1, &statement, nil)
        guard prepareResult == SQLITE_OK else {
            defer { sqlite3_finalize(statement) }
            if prepareResult & 0xff == SQLITE_BUSY { throw SQLiteBusyError(message: currentErrorMessage()) }
            throw statementError()
        }
        defer { sqlite3_finalize(statement) }

        let stepResult = sqlite3_step(statement)
        guard stepResult == SQLITE_ROW else {
            if stepResult & 0xff == SQLITE_BUSY { throw SQLiteBusyError(message: currentErrorMessage()) }
            throw statementError()
        }
        let mode = string(column: 0, statement: statement)
        guard mode.lowercased() == "wal" else {
            throw PersistenceError.openFailed("could not switch storage to WAL journal mode (got \"\(mode)\")")
        }
    }

    private func currentErrorMessage() -> String {
        database.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
    }

    // MARK: - Migrations

    /// Creates `schema_version` if missing, then applies every pending migration inside a single
    /// `BEGIN IMMEDIATE … COMMIT` transaction: two connections racing to open the same fresh database will
    /// serialize on that transaction rather than both running the same DDL.
    private func migrate() throws {
        try execute("CREATE TABLE IF NOT EXISTS schema_version (version INTEGER NOT NULL);")

        try inTransaction {
            let version = try currentSchemaVersionOrZero()
            if version < 1 { try migrateToV1() }
            if version < 2 { try migrateToV2() }
            if version < 3 { try migrateToV3() }
            if version < 4 { try migrateToV4() }
            if version < 5 { try migrateToV5() }
            if version < 6 { try migrateToV6() }
        }
    }

    /// The schema version, or 0 when `schema_version` has no row yet (a brand-new database).
    private func currentSchemaVersionOrZero() throws -> Int {
        var statement: OpaquePointer?
        try prepare("SELECT version FROM schema_version LIMIT 1", statement: &statement)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(statement, 0))
    }

    private func setSchemaVersion(_ version: Int) throws {
        try execute("DELETE FROM schema_version;")
        var statement: OpaquePointer?
        try prepare("INSERT INTO schema_version (version) VALUES (?)", statement: &statement)
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(version))
        guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
    }

    private func migrateToV1() throws {
        try execute("""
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
        """)
        try setSchemaVersion(1)
    }

    private func migrateToV2() throws {
        try execute("""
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
        """)
        try setSchemaVersion(2)
    }

    /// V4: the exact command of a tool-command cleanup (Developer Data), so its receipt says what ran.
    private func migrateToV4() throws {
        try execute("ALTER TABLE cleanup_receipts ADD COLUMN command TEXT;")
        try setSchemaVersion(4)
    }

    /// V5: Developer Data sizes per scan, so BranchSpace can say what grew.
    private func migrateToV5() throws {
        try execute("""
        CREATE TABLE IF NOT EXISTS devdata_sizes (
            target_id TEXT NOT NULL,
            measured_at REAL NOT NULL,
            bytes INTEGER NOT NULL,
            PRIMARY KEY (target_id, measured_at)
        );
        """)
        try setSchemaVersion(5)
    }

    /// V6: one value per series, key and day, for the redesign's histories (free space, Docker cache, app launches).
    private func migrateToV6() throws {
        try execute("""
        CREATE TABLE IF NOT EXISTS daily_samples (
            series TEXT NOT NULL,
            key TEXT NOT NULL,
            day REAL NOT NULL,
            value INTEGER NOT NULL,
            PRIMARY KEY (series, key, day)
        );
        """)
        try setSchemaVersion(6)
    }

    private func migrateToV3() throws {
        try execute("ALTER TABLE cleanup_receipts ADD COLUMN repository_name TEXT;")
        try execute("ALTER TABLE cleanup_receipts ADD COLUMN branch_name TEXT;")
        try execute("""
        CREATE TABLE IF NOT EXISTS cleanup_results (
            receipt_id TEXT NOT NULL,
            ordinal INTEGER NOT NULL,
            path TEXT NOT NULL,
            outcome TEXT NOT NULL,
            trash_path TEXT,
            device INTEGER,
            inode INTEGER,
            message TEXT,
            PRIMARY KEY (receipt_id, ordinal)
        );
        """)
        try execute("""
        CREATE TABLE IF NOT EXISTS scan_cache (
            root TEXT PRIMARY KEY,
            version INTEGER NOT NULL,
            saved_at REAL NOT NULL,
            payload BLOB NOT NULL
        );
        """)
        try setSchemaVersion(3)
    }

    // MARK: - Receipt row helpers

    /// Writes a receipt's row and replaces its `cleanup_results` rows as one atomic unit: either both
    /// changes land, or (on any error, e.g. `insertReceiptRow` hitting an existing id) neither does.
    /// Shared by `save(receipt:)` (upsert) and `insertPlannedReceipt` (insert-only, never silently
    /// replaces an existing receipt).
    private func writeReceipt(_ receipt: CleanupReceipt, allowReplacingExisting: Bool) throws {
        try inTransaction {
            try replaceResults(receiptID: receipt.id, results: receipt.results)
            if allowReplacingExisting {
                try upsertReceiptRow(receipt)
            } else {
                try insertReceiptRow(receipt)
            }
        }
    }

    private func upsertReceiptRow(_ receipt: CleanupReceipt) throws {
        try writeReceiptRow(receipt, sql: """
        INSERT OR REPLACE INTO cleanup_receipts
        (id, project_id, mode, created_at, paths_json, estimated_bytes, status, wake_command, repository_name, branch_name, command)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """)
    }

    /// Plain `INSERT`: fails with a constraint error (via `statementError()`) if `receipt.id` already
    /// exists, rather than silently replacing it.
    private func insertReceiptRow(_ receipt: CleanupReceipt) throws {
        try writeReceiptRow(receipt, sql: """
        INSERT INTO cleanup_receipts
        (id, project_id, mode, created_at, paths_json, estimated_bytes, status, wake_command, repository_name, branch_name, command)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """)
    }

    private func writeReceiptRow(_ receipt: CleanupReceipt, sql: String) throws {
        var statement: OpaquePointer?
        try prepare(sql, statement: &statement)
        defer { sqlite3_finalize(statement) }
        bind(text: receipt.id, at: 1, statement: statement)
        bind(text: receipt.projectID, at: 2, statement: statement)
        bind(text: receipt.mode.rawValue, at: 3, statement: statement)
        sqlite3_bind_double(statement, 4, receipt.createdAt.timeIntervalSince1970)
        bind(text: try encoded(receipt.paths), at: 5, statement: statement)
        sqlite3_bind_int64(statement, 6, sqlite3_int64(receipt.estimatedBytes))
        bind(text: receipt.status.rawValue, at: 7, statement: statement)
        if let wakeCommand = receipt.wakeCommand { bind(text: wakeCommand, at: 8, statement: statement) } else { sqlite3_bind_null(statement, 8) }
        if let repositoryName = receipt.repositoryName { bind(text: repositoryName, at: 9, statement: statement) } else { sqlite3_bind_null(statement, 9) }
        if let branchName = receipt.branchName { bind(text: branchName, at: 10, statement: statement) } else { sqlite3_bind_null(statement, 10) }
        if let command = receipt.command { bind(text: command, at: 11, statement: statement) } else { sqlite3_bind_null(statement, 11) }
        guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
    }

    private func receiptExists(_ id: String) throws -> Bool {
        var statement: OpaquePointer?
        try prepare("SELECT 1 FROM cleanup_receipts WHERE id = ? LIMIT 1", statement: &statement)
        defer { sqlite3_finalize(statement) }
        bind(text: id, at: 1, statement: statement)
        return sqlite3_step(statement) == SQLITE_ROW
    }

    private func replaceResults(receiptID: String, results: [CandidateResult]) throws {
        var deleteStatement: OpaquePointer?
        try prepare("DELETE FROM cleanup_results WHERE receipt_id = ?", statement: &deleteStatement)
        bind(text: receiptID, at: 1, statement: deleteStatement)
        guard sqlite3_step(deleteStatement) == SQLITE_DONE else {
            sqlite3_finalize(deleteStatement)
            throw statementError()
        }
        sqlite3_finalize(deleteStatement)

        for (ordinal, result) in results.enumerated() {
            try insertResultRow(receiptID: receiptID, ordinal: ordinal, result: result)
        }
    }

    private func insertResultRow(receiptID: String, ordinal: Int, result: CandidateResult) throws {
        let sql = """
        INSERT OR REPLACE INTO cleanup_results
        (receipt_id, ordinal, path, outcome, trash_path, device, inode, message)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        """
        var statement: OpaquePointer?
        try prepare(sql, statement: &statement)
        defer { sqlite3_finalize(statement) }
        bind(text: receiptID, at: 1, statement: statement)
        sqlite3_bind_int64(statement, 2, Int64(ordinal))
        bind(text: result.path, at: 3, statement: statement)

        switch result.outcome {
        case .trashed(let trashPath, let device, let inode):
            bind(text: "trashed", at: 4, statement: statement)
            bind(text: trashPath, at: 5, statement: statement)
            if let device { sqlite3_bind_int64(statement, 6, device) } else { sqlite3_bind_null(statement, 6) }
            if let inode { sqlite3_bind_int64(statement, 7, Int64(bitPattern: inode)) } else { sqlite3_bind_null(statement, 7) }
            sqlite3_bind_null(statement, 8)
        case .removed:
            bind(text: "removed", at: 4, statement: statement)
            sqlite3_bind_null(statement, 5)
            sqlite3_bind_null(statement, 6)
            sqlite3_bind_null(statement, 7)
            sqlite3_bind_null(statement, 8)
        case .skipped(let reason):
            bind(text: "skipped", at: 4, statement: statement)
            sqlite3_bind_null(statement, 5)
            sqlite3_bind_null(statement, 6)
            sqlite3_bind_null(statement, 7)
            bind(text: reason, at: 8, statement: statement)
        case .failed(let message):
            bind(text: "failed", at: 4, statement: statement)
            sqlite3_bind_null(statement, 5)
            sqlite3_bind_null(statement, 6)
            sqlite3_bind_null(statement, 7)
            bind(text: message, at: 8, statement: statement)
        }
        guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
    }

    private func results(forReceiptID receiptID: String) throws -> [CandidateResult] {
        var statement: OpaquePointer?
        try prepare(
            "SELECT path, outcome, trash_path, device, inode, message FROM cleanup_results WHERE receipt_id = ? ORDER BY ordinal ASC",
            statement: &statement
        )
        defer { sqlite3_finalize(statement) }
        bind(text: receiptID, at: 1, statement: statement)

        var values: [CandidateResult] = []
        var stepResult = sqlite3_step(statement)
        while stepResult == SQLITE_ROW {
            let path = string(column: 0, statement: statement)
            let outcomeText = string(column: 1, statement: statement)
            let trashPath = optionalString(column: 2, statement: statement)
            let device: Int64? = sqlite3_column_type(statement, 3) == SQLITE_NULL ? nil : sqlite3_column_int64(statement, 3)
            let inode: UInt64? = sqlite3_column_type(statement, 4) == SQLITE_NULL ? nil : UInt64(bitPattern: sqlite3_column_int64(statement, 4))
            let message = optionalString(column: 5, statement: statement)

            let outcome: CandidateResult.Outcome
            switch outcomeText {
            case "trashed":
                guard let trashPath else {
                    throw PersistenceError.statementFailed("cleanup_results row for receipt \(receiptID) path \(path) is trashed but has no trash_path")
                }
                outcome = .trashed(trashPath: trashPath, device: device, inode: inode)
            case "removed":
                outcome = .removed
            case "skipped":
                outcome = .skipped(reason: message ?? "")
            case "failed":
                outcome = .failed(message: message ?? "")
            default:
                throw PersistenceError.statementFailed("cleanup_results row for receipt \(receiptID) path \(path) has unknown outcome \"\(outcomeText)\"")
            }
            values.append(CandidateResult(path: path, outcome: outcome))
            stepResult = sqlite3_step(statement)
        }
        guard stepResult == SQLITE_DONE else { throw statementError() }
        return values
    }

    // MARK: - Low-level helpers

    /// Runs `body` inside `BEGIN IMMEDIATE … COMMIT`, rolling back on any error (via `try?`, so a failed
    /// `ROLLBACK` — e.g. no transaction was actually open — never masks the original error) and rethrowing
    /// it. Used for every multi-statement write, so a partial failure never leaves torn state on disk or
    /// visible to another connection.
    private func inTransaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE;")
        do {
            let result = try body()
            try execute("COMMIT;")
            return result
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    private func standardizedPath(_ url: URL) -> String {
        url.standardizedFileURL.path
    }

    private func execute(_ sql: String) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(database, sql, nil, nil, &errorMessage) == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? "unknown error"
            sqlite3_free(errorMessage)
            throw PersistenceError.statementFailed(message)
        }
    }

    private func prepare(_ sql: String, statement: inout OpaquePointer?) throws {
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { throw statementError() }
    }

    private func bind(text: String, at index: Int32, statement: OpaquePointer?) {
        sqlite3_bind_text(statement, index, text, -1, SQLITE_TRANSIENT)
    }

    private func string(column: Int32, statement: OpaquePointer?) -> String {
        guard let cString = sqlite3_column_text(statement, column) else { return "" }
        return String(cString: cString)
    }

    private func optionalString(column: Int32, statement: OpaquePointer?) -> String? {
        sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : string(column: column, statement: statement)
    }

    private func statementError() -> PersistenceError {
        PersistenceError.statementFailed(database.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "unknown error")
    }

    private func encoded<T: Encodable>(_ value: T) throws -> String {
        String(data: try JSONEncoder().encode(value), encoding: .utf8) ?? "null"
    }

    private func decoded<T: Decodable>(_ type: T.Type, from value: String) -> T? {
        try? JSONDecoder().decode(type, from: Data(value.utf8))
    }

    /// Decodes JSON that must be well-formed: unlike `decoded(_:from:)`, corruption throws instead of
    /// silently becoming an empty/default value.
    private func decodeStrict<T: Decodable>(_ type: T.Type, from value: String, context: String) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: Data(value.utf8))
        } catch {
            throw PersistenceError.statementFailed("corrupt \(context): \(error.localizedDescription)")
        }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
