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

public final class SQLiteStore: @unchecked Sendable {
    private var database: OpaquePointer?

    public init(url: URL) throws {
        if sqlite3_open_v2(url.path, &database, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            let message = database.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            sqlite3_close(database)
            database = nil
            throw PersistenceError.openFailed(message)
        }
        try execute("CREATE TABLE IF NOT EXISTS schema_version (version INTEGER NOT NULL);")
        try execute("INSERT INTO schema_version (version) SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM schema_version);")
        let version = try schemaVersion()
        if version < 1 { try migrateToV1() }
        if version < 2 { try migrateToV2() }
    }

    deinit {
        if let database { sqlite3_close(database) }
    }

    public func save(receipt: CleanupReceipt) throws {
        let sql = """
        INSERT OR REPLACE INTO cleanup_receipts
        (id, project_id, mode, created_at, paths_json, estimated_bytes, status, wake_command)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        """
        var statement: OpaquePointer?
        try prepare(sql, statement: &statement)
        defer { sqlite3_finalize(statement) }
        let pathsJSON = try String(data: JSONEncoder().encode(receipt.paths), encoding: .utf8) ?? "[]"
        bind(text: receipt.id, at: 1, statement: statement)
        bind(text: receipt.projectID, at: 2, statement: statement)
        bind(text: receipt.mode.rawValue, at: 3, statement: statement)
        sqlite3_bind_double(statement, 4, receipt.createdAt.timeIntervalSince1970)
        bind(text: pathsJSON, at: 5, statement: statement)
        sqlite3_bind_int64(statement, 6, sqlite3_int64(receipt.estimatedBytes))
        bind(text: receipt.status.rawValue, at: 7, statement: statement)
        if let wakeCommand = receipt.wakeCommand { bind(text: wakeCommand, at: 8, statement: statement) } else { sqlite3_bind_null(statement, 8) }
        guard sqlite3_step(statement) == SQLITE_DONE else { throw statementError() }
    }

    public func receipts() throws -> [CleanupReceipt] {
        var statement: OpaquePointer?
        try prepare("SELECT id, project_id, mode, created_at, paths_json, estimated_bytes, status, wake_command FROM cleanup_receipts ORDER BY created_at DESC", statement: &statement)
        defer { sqlite3_finalize(statement) }

        var values: [CleanupReceipt] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = string(column: 0, statement: statement)
            let projectID = string(column: 1, statement: statement)
            let mode = CleanupMode(rawValue: string(column: 2, statement: statement)) ?? .trash
            let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 3))
            let pathsJSON = string(column: 4, statement: statement)
            let paths = (try? JSONDecoder().decode([String].self, from: Data(pathsJSON.utf8))) ?? []
            let estimatedBytes = UInt64(max(0, sqlite3_column_int64(statement, 5)))
            let status = CleanupStatus(rawValue: string(column: 6, statement: statement)) ?? .failed
            let wakeCommand: String? = sqlite3_column_type(statement, 7) == SQLITE_NULL ? nil : string(column: 7, statement: statement)
            values.append(CleanupReceipt(id: id, projectID: projectID, mode: mode, createdAt: createdAt, paths: paths, estimatedBytes: estimatedBytes, status: status, wakeCommand: wakeCommand))
        }
        return values
    }

    public func save(scan: ScanSnapshot) throws {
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
        try execute("UPDATE schema_version SET version = 1")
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
        UPDATE schema_version SET version = 2;
        """)
    }

    private func schemaVersion() throws -> Int {
        var statement: OpaquePointer?
        try prepare("SELECT version FROM schema_version LIMIT 1", statement: &statement)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw statementError() }
        return Int(sqlite3_column_int(statement, 0))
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

    private func statementError() -> PersistenceError {
        PersistenceError.statementFailed(database.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "unknown error")
    }

    private func encoded<T: Encodable>(_ value: T) throws -> String {
        String(data: try JSONEncoder().encode(value), encoding: .utf8) ?? "null"
    }

    private func decoded<T: Decodable>(_ type: T.Type, from value: String) -> T? {
        try? JSONDecoder().decode(type, from: Data(value.utf8))
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
