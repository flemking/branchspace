import Foundation

/// Creates throwaway Git repositories for tests.
///
/// Git runs hermetically: global and system configuration and inherited `GIT_*` variables are ignored,
/// so a developer's signing, hook, template or default-branch settings can neither hang nor alter a fixture.
public enum ShellGitRepository {
    public static func create(at url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try git(["init", "-q"], at: url)
        try git(["config", "user.email", "branchspace-tests@example.invalid"], at: url)
        try git(["config", "user.name", "BranchSpace Tests"], at: url)
        try Data("# Fixture\n".utf8).write(to: url.appendingPathComponent("README.md"))
        try git(["add", "README.md"], at: url)
        try git(["commit", "-q", "-m", "Initial fixture"], at: url)
    }

    /// Runs git hermetically in `directory` and returns its standard output.
    ///
    /// `executableURL` selects the git binary, e.g. the one BranchSpace itself resolves. No BranchSpace hardening
    /// is applied, so tests can use this as the "plain git" positive control for repository-config attacks.
    @discardableResult
    public static func git(
        _ arguments: [String],
        at directory: URL,
        executableURL: URL = URL(fileURLWithPath: "/usr/bin/git")
    ) throws -> String {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = ["-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"] + arguments
        process.currentDirectoryURL = directory
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        environment["GIT_CONFIG_GLOBAL"] = "/dev/null"
        environment["GIT_CONFIG_NOSYSTEM"] = "1"
        process.environment = environment
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()

        // Drain both pipes while git runs; waiting for exit first deadlocks once output fills a pipe buffer.
        let errorDrain = PipeDrain(errors.fileHandleForReading)
        let stdout = output.fileHandleForReading.readDataToEndOfFile()
        let stderr = errorDrain.waitForEnd()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let message = String(decoding: stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw GitFixtureError(
                arguments: arguments,
                status: process.terminationStatus,
                message: message.isEmpty ? String(decoding: stdout, as: UTF8.self) : message
            )
        }
        return String(decoding: stdout, as: UTF8.self)
    }
}

struct GitFixtureError: Error, CustomStringConvertible {
    let arguments: [String]
    let status: Int32
    let message: String

    var description: String {
        "git \(arguments.joined(separator: " ")) exited with status \(status): \(message)"
    }
}

/// Reads a pipe to its end on a background queue so another pipe can be drained at the same time.
private final class PipeDrain: @unchecked Sendable {
    // `data` is written once on the background queue before `finished` is signaled,
    // and read only after waiting on `finished`, so the semaphore orders every access.
    private let finished = DispatchSemaphore(value: 0)
    private var data = Data()

    init(_ handle: FileHandle) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            data = handle.readDataToEndOfFile()
            finished.signal()
        }
    }

    func waitForEnd() -> Data {
        finished.wait()
        return data
    }
}
