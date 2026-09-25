import Foundation

/// The PATH the user's login shell sets up. Apps opened from Finder get a minimal PATH that misses Homebrew, nvm,
/// Volta or Bun, so tools wouldn't be found without it.
public enum ShellEnvironment {
    private static let fallback = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

    public static func path() async -> String {
        await Task.detached(priority: .userInitiated) { resolve() }.value
    }

    public static func resolve() -> String {
        let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        // Interactive login, so .zshrc-style setups (nvm) apply too; markers keep banners out of the result.
        process.arguments = ["-ilc", "printf '__BS_PATH__%s__BS_PATH__' \"$PATH\""]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return withExtras(fallback) }
        let deadline = Date().addingTimeInterval(5)
        while process.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        if process.isRunning { process.terminate(); return withExtras(fallback) }
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return withExtras(parse(output) ?? fallback)
    }

    public static func parse(_ output: String) -> String? {
        let parts = output.components(separatedBy: "__BS_PATH__")
        guard parts.count >= 3, !parts[1].isEmpty else { return nil }
        return parts[1]
    }

    /// Adds the usual per-user tool folders that a shell setup might not export.
    public static func withExtras(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extras = ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.bun/bin", "\(home)/.volta/bin", "\(home)/Library/pnpm", "\(home)/.cargo/bin", "\(home)/go/bin"]
        var entries = path.split(separator: ":").map(String.init)
        for extra in extras where !entries.contains(extra) { entries.append(extra) }
        return entries.joined(separator: ":")
    }
}

/// How a tool command ended.
public struct ToolCommandResult: Equatable, Sendable {
    public let exitStatus: Int32
    public let output: String
    public let timedOut: Bool
    public var succeeded: Bool { exitStatus == 0 && !timedOut }

    public init(exitStatus: Int32, output: String, timedOut: Bool) {
        self.exitStatus = exitStatus
        self.output = output
        self.timedOut = timedOut
    }

    /// A one-line reason for a failure, fit to show.
    public var failureReason: String? {
        if succeeded { return nil }
        if timedOut { return "It took too long and was stopped." }
        if exitStatus == 127 { return "The tool isn't installed, or isn't on your shell's PATH." }
        let lastLine = output.split(separator: "\n").last.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        return lastLine.isEmpty ? "It stopped with exit code \(exitStatus)." : lastLine
    }
}

/// Runs a developer tool's own clean command: through `/usr/bin/env` with the login shell's PATH, no input (so it can
/// never wait on a prompt), no colors or spinners, from a temporary folder, with a time limit.
public struct ToolCommandRunner: Sendable {
    public var timeout: TimeInterval
    /// How much output to keep, in bytes (the most recent). Reports that are parsed need all of theirs.
    public var outputLimit: Int
    public init(timeout: TimeInterval = 15 * 60, outputLimit: Int = 256 * 1024) {
        self.timeout = timeout
        self.outputLimit = outputLimit
    }

    public func run(_ command: ToolCommand, onOutput: @escaping @Sendable (String) -> Void = { _ in }) async -> ToolCommandResult {
        let path = await ShellEnvironment.path()
        let timeout = self.timeout
        let limit = outputLimit
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: Self.runBlocking(command, path: path, timeout: timeout, outputLimit: limit, onOutput: onOutput))
            }
        }
    }

    static func runBlocking(_ command: ToolCommand, path: String, timeout: TimeInterval, outputLimit: Int = 256 * 1024, onOutput: @escaping @Sendable (String) -> Void) -> ToolCommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [command.executable] + command.arguments
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = path
        environment["CI"] = "1"
        environment["NO_COLOR"] = "1"
        environment["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let collected = OutputBuffer(limit: outputLimit)
        // Bytes are kept as they come and decoded once at the end: a chunk can end mid-character.
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            collected.append(data)
            onOutput(String(decoding: data, as: UTF8.self))
        }
        do { try process.run() } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return ToolCommandResult(exitStatus: 127, output: error.localizedDescription, timedOut: false)
        }
        let deadline = Date().addingTimeInterval(timeout)
        var timedOut = false
        while process.isRunning {
            if Date() > deadline { timedOut = true; process.terminate(); break }
            Thread.sleep(forTimeInterval: 0.1)
        }
        process.waitUntilExit()
        pipe.fileHandleForReading.readabilityHandler = nil
        let rest = pipe.fileHandleForReading.readDataToEndOfFile()
        if !rest.isEmpty {
            collected.append(rest)
            onOutput(String(decoding: rest, as: UTF8.self))
        }
        return ToolCommandResult(exitStatus: process.terminationStatus, output: collected.text, timedOut: timedOut)
    }
}

private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var value = Data()
    init(limit: Int) { self.limit = limit }
    var text: String { lock.withLock { String(decoding: value, as: UTF8.self) } }
    func append(_ chunk: Data) {
        lock.withLock {
            value.append(chunk)
            if value.count > limit { value = Data(value.suffix(limit)) }
        }
    }
}
