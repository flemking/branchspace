import Foundation

/// The environment every Git invocation runs with, built from scratch rather than inherited.
///
/// Only identity and location variables pass through (so the user's global Git configuration and excludes
/// file still apply); nothing like `GIT_DIR`, `GIT_CONFIG_*`, `DYLD_*` or a user-controlled `PATH` can reach Git.
enum GitEnvironment {
    static let inheritedKeys = ["HOME", "USER", "LOGNAME", "TMPDIR", "XDG_CONFIG_HOME"]

    static func make(from parent: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var environment: [String: String] = [:]
        for key in inheritedKeys {
            if let value = parent[key] { environment[key] = value }
        }
        environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        environment["LC_ALL"] = "C"
        environment["GIT_OPTIONAL_LOCKS"] = "0"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["GIT_NO_LAZY_FETCH"] = "1"
        return environment
    }
}

/// Runs a program to completion with a deadline, draining stdout and stderr while it runs.
///
/// Both pipes are read on background threads from the moment the process starts, so a program that writes more
/// than a pipe buffer can never block waiting for us. The deadline covers both the process exiting and its
/// output reaching end-of-file (a grandchild that keeps a pipe open cannot hang the caller either).
enum ProcessLauncher {
    struct Output {
        let status: Int32
        let stdout: Data
        let stderr: Data
    }

    enum Failure: Error {
        case launchFailed
        case timedOut
        case readFailed(String)
    }

    /// How long a program gets to exit after `SIGTERM` before it is sent `SIGKILL`.
    static let terminationGracePeriod: TimeInterval = 1

    static func run(
        executableURL: URL,
        arguments: [String],
        directory: URL?,
        environment: [String: String],
        timeout: TimeInterval
    ) throws(Failure) -> Output {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        if let directory { process.currentDirectoryURL = directory }
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }

        do {
            try process.run()
        } catch {
            throw .launchFailed
        }
        let deadline = DispatchTime.now() + timeout
        let stdoutReader = PipeReader(output.fileHandleForReading)
        let stderrReader = PipeReader(errors.fileHandleForReading)

        guard exited.wait(timeout: deadline) == .success else {
            stop(process, exited: exited)
            throw .timedOut
        }
        guard let stdout = stdoutReader.result(before: deadline), let stderr = stderrReader.result(before: deadline) else {
            throw .timedOut
        }
        switch (stdout, stderr) {
        case (.success(let stdout), .success(let stderr)):
            return Output(status: process.terminationStatus, stdout: stdout, stderr: stderr)
        case (.failure(let error), _), (_, .failure(let error)):
            throw .readFailed(error.localizedDescription)
        }
    }

    private static func stop(_ process: Process, exited: DispatchSemaphore) {
        process.terminate()
        guard exited.wait(timeout: .now() + terminationGracePeriod) == .timedOut else { return }
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
        }
        _ = exited.wait(timeout: .now() + terminationGracePeriod)
    }
}

/// Reads a pipe to its end on a background queue.
private final class PipeReader: @unchecked Sendable {
    // `result` is written once on the background queue before `finished` is signaled, and read only after a
    // successful wait on `finished`, so the semaphore orders every access.
    private let finished = DispatchSemaphore(value: 0)
    private var result: Result<Data, any Error> = .success(Data())

    init(_ handle: FileHandle) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            result = Result { try handle.readToEnd() ?? Data() }
            // Closed now, not when the object is released: a scan is one long task, so that would be at its end, and a
            // whole-Mac scan runs more Git commands than an app may have files open (256).
            try? handle.close()
            finished.signal()
        }
    }

    /// The pipe's full contents, or `nil` when it has not reached end-of-file by `deadline`.
    func result(before deadline: DispatchTime) -> Result<Data, any Error>? {
        finished.wait(timeout: deadline) == .success ? result : nil
    }
}
