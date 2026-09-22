import Foundation
import BranchSpaceModels

public enum GitEngineError: Error, LocalizedError, Sendable, Equatable {
    case executableUnavailable
    case commandFailed(String)
    case invalidRepository(URL)
    case unreadableRoot(URL)
    case gitUnavailable
    case timedOut(command: String)
    case undecodableOutput(command: String)
    case unsafeFilterDriver

    public var errorDescription: String? {
        switch self {
        case .executableUnavailable: return "The git executable could not be started."
        case .commandFailed(let message): return message
        case .invalidRepository(let url): return "Not a Git repository: \(url.path)"
        case .unreadableRoot(let url): return "BranchSpace could not read the selected folder: \(url.path)"
        case .gitUnavailable:
            return "Git wasn’t found on this Mac. Install the Xcode Command Line Tools with `xcode-select --install`, then scan again."
        case .timedOut(let command):
            return "Git took too long to answer (`\(command)`), so BranchSpace stopped it."
        case .undecodableOutput(let command):
            return "Git returned output BranchSpace couldn’t read as text (`\(command)`)."
        case .unsafeFilterDriver:
            return "This repository defines a filter BranchSpace can’t safely disable, so its changes weren’t checked."
        }
    }
}

/// The outcome of one Git invocation. A non-zero `status` is an answer, not an error.
public struct GitResult: Sendable {
    public let status: Int32
    public let stdout: String
    public let stderr: String
}

public struct GitCommandRunner: Sendable {
    private enum Program: Sendable {
        case git
        /// Test seam: runs this program with the arguments verbatim, through the same launch machinery.
        case custom(URL)
    }

    private let program: Program

    public init() {
        program = .git
    }

    /// Runs `executableURL` instead of Git, with the arguments exactly as given. Tests use it to exercise the
    /// pipe-draining and timeout machinery with a program such as `/bin/sleep`.
    init(executableURL: URL) {
        program = .custom(executableURL)
    }

    /// Runs Git and returns its exit status and output.
    ///
    /// Throws only when Git cannot answer at all: it is not installed, cannot be launched, exceeds `timeout`,
    /// or prints output that is not UTF-8. A non-zero exit status is returned for the caller to interpret.
    public func execute(_ arguments: [String], at directory: URL, timeout: TimeInterval = 20) throws -> GitResult {
        ThreadDiagnostics.assertOffMain("GitCommandRunner.execute")
        switch program {
        case .custom(let executableURL):
            let command = ([executableURL.lastPathComponent] + arguments).joined(separator: " ")
            return try launch(executableURL, arguments, at: directory, timeout: timeout, command: command)
        case .git:
            guard let git = GitExecutable.resolved else { throw GitEngineError.gitUnavailable }
            let command = (["git"] + arguments).joined(separator: " ")
            var hardened = Self.hardeningArguments
            if arguments.first == "status" {
                // `status` is the only command BranchSpace runs that can invoke filter drivers or recurse into
                // submodules, so it also neutralizes the repository's own drivers and ignores submodules.
                let drivers = try repositoryFilterDrivers(git: git, at: directory, timeout: timeout, command: command)
                hardened += drivers.flatMap(Self.neutralizingArguments(forFilter:))
                // Options must precede a `--` separator, after which Git reads pathspecs.
                var statusArguments = arguments
                statusArguments.insert("--ignore-submodules=all", at: arguments.firstIndex(of: "--") ?? arguments.endIndex)
                hardened += statusArguments
            } else {
                hardened += arguments
            }
            return try launch(git, hardened, at: directory, timeout: timeout, command: command)
        }
    }

    /// Prefixed to every Git invocation so repository configuration cannot run commands or take locks:
    /// no fsmonitor command, no hooks, no implicitly discovered bare repositories, no optional index writes.
    static let hardeningArguments = [
        "-c", "core.fsmonitor=false",
        "-c", "core.hooksPath=/dev/null",
        "-c", "safe.bareRepository=explicit",
        "--no-optional-locks"
    ]

    static func neutralizingArguments(forFilter name: String) -> [String] {
        [
            "-c", "filter.\(name).clean=",
            "-c", "filter.\(name).smudge=",
            "-c", "filter.\(name).process=",
            "-c", "filter.\(name).required=false"
        ]
    }

    /// Names of filter drivers defined in the repository's own configuration (local, its includes, and
    /// per-worktree). Global and system drivers such as Git LFS are left alone.
    private func repositoryFilterDrivers(git: URL, at directory: URL, timeout: TimeInterval, command: String) throws -> [String] {
        func query(_ scope: String) -> [String] {
            Self.hardeningArguments + ["config", scope, "--includes", "-z", "--name-only", "--get-regexp", "^filter\\."]
        }
        let local = try launch(git, query("--local"), at: directory, timeout: timeout, command: command)
        // `git config --get-regexp` exits 1 when nothing matches; anything else means the drivers are unknown,
        // and running `status` without neutralizing them would not be safe.
        guard local.status == 0 || local.status == 1 else {
            let message = local.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw GitEngineError.commandFailed(message.isEmpty ? "Git couldn’t read this repository’s configuration." : message)
        }
        var output = Array(local.stdout.utf8)
        // A non-zero exit means per-worktree configuration isn't enabled for a repository with several worktrees
        // (Git then ignores worktree configuration too) or defines no filters, so there is nothing more to
        // neutralize. A thrown error (timeout, undecodable output) leaves the drivers unknown and propagates.
        let worktree = try launch(git, query("--worktree"), at: directory, timeout: timeout, command: command)
        if worktree.status == 0 {
            output += [0] + Array(worktree.stdout.utf8)
        }
        return try Self.filterDriverNames(fromNULSeparatedKeys: output)
    }

    /// Driver names from `filter.<name>.<variable>` keys, parsed and deduplicated as raw bytes.
    ///
    /// Closed by construction: every name must be non-empty and use only `[A-Za-z0-9._-]`, or this throws
    /// `.unsafeFilterDriver` and `status` is not run. Anything else cannot be relied on to reach the same driver
    /// through `-c`: Git splits `-c` at the first `=`, `Process` rewrites non-ASCII arguments to decomposed
    /// Unicode while Git compares names byte for byte, and an empty name would produce no key at all.
    static func filterDriverNames(fromNULSeparatedKeys output: [UInt8]) throws -> [String] {
        let prefix = Array("filter.".utf8)
        var names: [[UInt8]] = []
        for key in output.split(separator: 0) {
            // The query matched `^filter\.`; a key that doesn't parse as `filter.<name>.<variable>` is unknown.
            guard key.starts(with: prefix),
                  let lastDot = key.lastIndex(of: UInt8(ascii: ".")),
                  lastDot >= key.startIndex + prefix.count
            else { throw GitEngineError.unsafeFilterDriver }
            let name = Array(key[(key.startIndex + prefix.count)..<lastDot])
            guard !name.isEmpty, name.allSatisfy(isAllowedInFilterName) else { throw GitEngineError.unsafeFilterDriver }
            if !names.contains(name) { names.append(name) }
        }
        return names.map { String(decoding: $0, as: UTF8.self) }
    }

    private static func isAllowedInFilterName(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
             UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "-"):
            return true
        default:
            return false
        }
    }

    /// Runs Git and returns its standard output, throwing `.commandFailed` when Git exits with a non-zero status.
    public func run(arguments: [String], at directory: URL) throws -> String {
        let result = try execute(arguments, at: directory)
        guard result.status == 0 else {
            let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw GitEngineError.commandFailed(message.isEmpty ? result.stdout : message)
        }
        return result.stdout
    }

    private func launch(_ executableURL: URL, _ arguments: [String], at directory: URL, timeout: TimeInterval, command: String) throws -> GitResult {
        let output: ProcessLauncher.Output
        do {
            output = try ProcessLauncher.run(
                executableURL: executableURL,
                arguments: arguments,
                directory: directory,
                environment: GitEnvironment.make(),
                timeout: timeout
            )
        } catch .launchFailed {
            throw GitEngineError.executableUnavailable
        } catch .timedOut {
            throw GitEngineError.timedOut(command: command)
        } catch .readFailed(let message) {
            throw GitEngineError.commandFailed("BranchSpace couldn’t read Git’s output (`\(command)`): \(message)")
        }
        guard
            let stdout = String(data: output.stdout, encoding: .utf8),
            let stderr = String(data: output.stderr, encoding: .utf8)
        else { throw GitEngineError.undecodableOutput(command: command) }
        return GitResult(status: output.status, stdout: stdout, stderr: stderr)
    }
}
