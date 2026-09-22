import Foundation
import BranchSpaceModels
import BranchSpacePersistence
import SafetyEngine
import ScannerCore

/// Where a command writes its output. Tests inject sinks that capture lines instead of touching the real
/// console, so assertions never depend on process stdout/stderr.
public struct CLIIO: Sendable {
    public var stdout: @Sendable (String) -> Void
    public var stderr: @Sendable (String) -> Void

    public init(
        stdout: @escaping @Sendable (String) -> Void = { print($0) },
        stderr: @escaping @Sendable (String) -> Void = { message in
            FileHandle.standardError.write(Data((message + "\n").utf8))
        }
    ) {
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// Everything a CLI command needs from the outside world, injectable so tests never scan real processes, touch
/// the real Trash, or open the app's real history database.
public struct CLIDependencies: Sendable {
    /// The current time, used to stamp receipts.
    public var now: @Sendable () -> Date
    /// Scans a folder for projects. Defaults to `ProjectScanner`.
    public var scan: @Sendable (URL, (@Sendable (ScanProgress) -> Void)?) throws -> ScanResult
    /// One sweep of running processes mapped onto the given project roots. Defaults to `ProcessUsageDetector`.
    public var usage: @Sendable ([URL]) -> [URL: ProjectUsage]
    /// Answers Git tracking questions during revalidation. Defaults to the hardened Git CLI provider.
    public var gitProvider: any GitTrackingProviding
    /// Moves an item to the Trash. Defaults to the real Trash; tests must override this.
    public var trash: @Sendable (URL) throws -> TrashedItem
    /// Permanently removes an item. Defaults to `FileManager`; tests must override this.
    public var remove: @Sendable (URL) throws -> Void
    /// Opens the history store. Defaults to the app's real database; tests must override this with a temp path,
    /// or with a fake `CLIHistoryStoring` to make one of its calls fail hermetically.
    public var historyStore: @Sendable () throws -> any CLIHistoryStoring
    /// Where command output goes.
    public var io: CLIIO

    public init(
        now: @escaping @Sendable () -> Date,
        scan: @escaping @Sendable (URL, (@Sendable (ScanProgress) -> Void)?) throws -> ScanResult,
        usage: @escaping @Sendable ([URL]) -> [URL: ProjectUsage],
        gitProvider: any GitTrackingProviding,
        trash: @escaping @Sendable (URL) throws -> TrashedItem,
        remove: @escaping @Sendable (URL) throws -> Void,
        historyStore: @escaping @Sendable () throws -> any CLIHistoryStoring,
        io: CLIIO = CLIIO()
    ) {
        self.now = now
        self.scan = scan
        self.usage = usage
        self.gitProvider = gitProvider
        self.trash = trash
        self.remove = remove
        self.historyStore = historyStore
        self.io = io
    }

    /// The production dependencies: a real scan, a real process sweep, the real Trash, and the app's history
    /// database — or, when `historyStoreURL` is given, a database at that path instead (tests use this to avoid
    /// the real one).
    public static func live(historyStoreURL: URL? = nil) -> CLIDependencies {
        CLIDependencies(
            now: { Date() },
            scan: { root, progress in try ProjectScanner().scan(root: root, progress: progress) },
            usage: { roots in ProcessUsageDetector().usage(for: roots) },
            gitProvider: GitCLITrackingProvider(),
            trash: CleanupExecutionHooks.moveToTrash,
            remove: { try FileManager.default.removeItem(at: $0) },
            historyStore: { try SQLiteStore(url: try historyStoreURL ?? Self.defaultHistoryStoreURL()) }
        )
    }

    private static func defaultHistoryStoreURL() throws -> URL {
        let directory = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("BranchSpace", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("history.sqlite")
    }
}
