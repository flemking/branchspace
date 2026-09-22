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
                hardened += arguments + ["--ignore-submodules=all"]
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
        var keys = Self.nulSeparated(local.stdout)
        // Fails when per-worktree configuration isn't enabled for a repository with several worktrees; Git then
        // ignores worktree configuration too, so there is nothing more to neutralize.
        if let worktree = try? launch(git, query("--worktree"), at: directory, timeout: timeout, command: command),
           worktree.status == 0 {
            keys += Self.nulSeparated(worktree.stdout)
        }
        var names: [String] = []
        for key in keys where key.hasPrefix("filter.") {
            // `filter.<name>.<variable>`; the name itself may contain dots.
            let subsectionAndVariable = key.dropFirst("filter.".count)
            guard let lastDot = subsectionAndVariable.lastIndex(of: ".") else { continue }
            let name = String(subsectionAndVariable[..<lastDot])
            if !name.isEmpty, !names.contains(name) { names.append(name) }
        }
        return names
    }

    private static func nulSeparated(_ output: String) -> [String] {
        output.split(separator: "\0").map(String.init)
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

public struct GitRepositoryDiscoverer: Sendable {
    private let runner: GitCommandRunner

    public init(runner: GitCommandRunner = GitCommandRunner()) {
        self.runner = runner
    }

    public func discover(in root: URL) throws -> [RepositoryRecord] {
        let candidates = try repositoryRoots(in: root)
        let scanBoundary = root.resolvingSymlinksInPath().standardizedFileURL
        var recordsByCommonDirectory: [String: RepositoryRecord] = [:]

        for candidate in candidates {
            let record = try discoverRepository(at: candidate)
            let worktrees = record.worktrees.filter { isWithin($0.path, root: scanBoundary) }
            guard !worktrees.isEmpty else { continue }
            let filtered = RepositoryRecord(
                id: record.id,
                repositoryName: record.repositoryName,
                root: record.root,
                worktrees: worktrees
            )
            let commonDirectory = try? runner.run(arguments: ["rev-parse", "--git-common-dir"], at: candidate)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let key = commonDirectory.map { URL(fileURLWithPath: $0, relativeTo: candidate).resolvingSymlinksInPath().standardizedFileURL.path }
                ?? record.root.resolvingSymlinksInPath().standardizedFileURL.path
            recordsByCommonDirectory[key] = merge(filtered, into: recordsByCommonDirectory[key])
        }

        return recordsByCommonDirectory.values.sorted { $0.root.path < $1.root.path }
    }

    public func mergedBranchNames(at repository: URL, base: String = "main") throws -> [String] {
        let output = try runner.run(arguments: ["branch", "--merged", base, "--format=%(refname:short)"], at: repository)
        return output.split(whereSeparator: \.isNewline).map(String.init).filter { $0 != base }
    }

    private func repositoryRoots(in root: URL) throws -> [URL] {
        let fileManager = FileManager.default
        var roots: [URL] = []
        guard (try? root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
            throw GitEngineError.unreadableRoot(root)
        }
        if fileManager.fileExists(atPath: root.appendingPathComponent(".git").path) {
            roots.append(root.standardizedFileURL)
        }
        guard let enumerator = fileManager.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsPackageDescendants]) else {
            throw GitEngineError.unreadableRoot(root)
        }
        while let item = enumerator.nextObject() as? URL {
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }

            if item.lastPathComponent == ".git" {
                let repository = item.deletingLastPathComponent().standardizedFileURL
                if !roots.contains(repository) { roots.append(repository) }
                enumerator.skipDescendants()
                continue
            }

            if values?.isDirectory == true, Self.skippedDirectoryNames.contains(item.lastPathComponent.lowercased()) {
                enumerator.skipDescendants()
            }
        }
        return roots.sorted { $0.path < $1.path }
    }

    private func discoverRepository(at repository: URL) throws -> RepositoryRecord {
        let topLevel = URL(fileURLWithPath: try runner.run(arguments: ["rev-parse", "--show-toplevel"], at: repository).trimmingCharacters(in: .whitespacesAndNewlines))
        let output = try runner.run(arguments: ["worktree", "list", "--porcelain"], at: topLevel)
        let worktrees = parseWorktrees(output, repository: topLevel)
        return RepositoryRecord(
            id: StableID.make(topLevel.path),
            repositoryName: topLevel.lastPathComponent,
            root: topLevel,
            worktrees: worktrees
        )
    }

    private func merge(_ record: RepositoryRecord, into existing: RepositoryRecord?) -> RepositoryRecord {
        guard let existing else { return record }
        var worktreesByPath = Dictionary(uniqueKeysWithValues: existing.worktrees.map { ($0.path.standardizedFileURL.path, $0) })
        for worktree in record.worktrees {
            worktreesByPath[worktree.path.standardizedFileURL.path] = worktree
        }
        return RepositoryRecord(
            id: existing.id,
            repositoryName: existing.repositoryName,
            root: existing.root,
            worktrees: worktreesByPath.values.sorted { $0.path.path < $1.path.path }
        )
    }

    private func isWithin(_ path: URL, root: URL) -> Bool {
        let path = path.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let root = root.pathComponents
        return path.count >= root.count && Array(path.prefix(root.count)) == root
    }

    private static let skippedDirectoryNames: Set<String> = [
        ".git", ".svn", ".hg", "node_modules", ".next", ".nuxt", ".svelte-kit", ".turbo",
        ".parcel-cache", ".vite", ".angular", "dist", "build", "out", "coverage", "storybook-static",
        ".cache", "deriveddata", "pods", ".build", "target", "vendor", "tmp"
    ]

    private func parseWorktrees(_ output: String, repository: URL) -> [WorktreeRecord] {
        let blocks = output.components(separatedBy: "\n\n").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return blocks.enumerated().compactMap { index, block in
            let lines = block.split(whereSeparator: \.isNewline).map(String.init)
            guard let worktreeLine = lines.first(where: { $0.hasPrefix("worktree ") }) else { return nil }
            let path = URL(fileURLWithPath: String(worktreeLine.dropFirst("worktree ".count)))
            let branch = lines.first(where: { $0.hasPrefix("branch ") })?.replacingOccurrences(of: "branch refs/heads/", with: "") ?? "HEAD"
            let dirty = (try? runner.run(arguments: ["status", "--porcelain"], at: path))?.isEmpty == false
            return WorktreeRecord(
                id: StableID.make(path.path),
                path: path,
                branchName: branch,
                isMainWorktree: path.standardizedFileURL == repository.standardizedFileURL && index == 0,
                gitState: dirty ? .dirty : .clean
            )
        }
    }
}

private enum StableID {
    static func make(_ value: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(hash, radix: 16)
    }
}
