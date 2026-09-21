import Foundation
import BranchSpaceModels

public enum GitEngineError: Error, LocalizedError, Sendable {
    case executableUnavailable
    case commandFailed(String)
    case invalidRepository(URL)
    case unreadableRoot(URL)

    public var errorDescription: String? {
        switch self {
        case .executableUnavailable: return "The git executable could not be started."
        case .commandFailed(let message): return message
        case .invalidRepository(let url): return "Not a Git repository: \(url.path)"
        case .unreadableRoot(let url): return "BranchSpace could not read the selected folder: \(url.path)"
        }
    }
}

public struct GitCommandRunner: Sendable {
    public init() {}

    public func run(arguments: [String], at directory: URL) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        process.currentDirectoryURL = directory
        let output = Pipe()
        let error = Pipe()
        process.standardOutput = output
        process.standardError = error
        do {
            try process.run()
        } catch {
            throw GitEngineError.executableUnavailable
        }
        process.waitUntilExit()
        let stdout = String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: error.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            throw GitEngineError.commandFailed(stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? stdout : stderr)
        }
        return stdout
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
                isDirty: dirty
            )
        }
    }
}

public enum ShellGitRepository {
    public static func create(at url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let runner = GitCommandRunner()
        _ = try runner.run(arguments: ["init", "-q"], at: url)
        _ = try runner.run(arguments: ["config", "user.email", "branchspace-tests@example.invalid"], at: url)
        _ = try runner.run(arguments: ["config", "user.name", "BranchSpace Tests"], at: url)
        try Data("# Fixture\n".utf8).write(to: url.appendingPathComponent("README.md"))
        _ = try runner.run(arguments: ["add", "README.md"], at: url)
        _ = try runner.run(arguments: ["commit", "-q", "-m", "Initial fixture"], at: url)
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
