import Foundation
import BranchSpaceModels

/// A folder discovery skipped, and why.
public struct GitDiscoveryFailure: Equatable, Sendable {
    public let path: URL
    public let kind: ScanIssue.Kind
    public let message: String

    public init(path: URL, kind: ScanIssue.Kind, message: String) {
        self.path = path
        self.kind = kind
        self.message = message
    }
}

/// The repositories found under a scan root, plus every folder that could not be inspected.
public struct GitDiscoveryResult: Equatable, Sendable {
    public let repositories: [RepositoryRecord]
    public let failures: [GitDiscoveryFailure]

    public init(repositories: [RepositoryRecord], failures: [GitDiscoveryFailure]) {
        self.repositories = repositories
        self.failures = failures
    }
}

public struct GitRepositoryDiscoverer: Sendable {
    private let runner: GitCommandRunner

    public init(runner: GitCommandRunner = GitCommandRunner()) {
        self.runner = runner
    }

    /// Finds every Git working tree under `root`. Throws only when `root` itself can't be read; a repository
    /// Git can't inspect becomes a failure and discovery continues with the rest.
    ///
    /// - Parameters:
    ///   - isCancelled: checked for every folder walked, repository inspected and worktree read; once it returns
    ///     true discovery throws `CancellationError`.
    ///   - progress: called with the number of repositories found so far, each time one is finished.
    public func discover(
        in root: URL,
        isCancelled: @Sendable () -> Bool = { false },
        progress: ((Int) -> Void)? = nil
    ) throws -> GitDiscoveryResult {
        let scan = try repositoryRoots(in: root, isCancelled: isCancelled)
        var failures = scan.failures
        let scanBoundary = CanonicalPath.of(root)

        // Several candidates (a repository and its linked worktrees) can share one repository; list its worktrees once.
        var groups: [(commonDirectory: String, topLevel: URL)] = []
        for candidate in scan.candidates {
            if isCancelled() { throw CancellationError() }
            do {
                let identity = try repositoryIdentity(of: candidate)
                if !groups.contains(where: { $0.commonDirectory == identity.commonDirectory }) {
                    groups.append(identity)
                }
            } catch {
                failures.append(Self.gitFailure(at: candidate, error))
            }
        }

        var repositories: [RepositoryRecord] = []
        for group in groups {
            if isCancelled() { throw CancellationError() }
            let entries: [WorktreeListEntry]
            do {
                entries = try listWorktrees(at: group.topLevel)
            } catch {
                failures.append(Self.gitFailure(at: group.topLevel, error))
                continue
            }
            // Only worktrees inside the scan root are inspected; `status` never runs outside it.
            let inBoundary = Self.uniqued(entries.filter { isWithin($0.path, boundary: scanBoundary) })
            guard !inBoundary.isEmpty else { continue }
            var worktrees: [WorktreeRecord] = []
            for entry in inBoundary {
                if isCancelled() { throw CancellationError() }
                worktrees.append(WorktreeRecord(
                    id: StableID.make(entry.path.path),
                    path: entry.path,
                    branchName: entry.branchName,
                    isMainWorktree: entry.isMainWorktree,
                    gitState: workingState(of: entry.path)
                ))
            }
            // The repository is its main worktree, not whichever of its checkouts the walk reached first: agent tools
            // park linked worktrees in dot-folders (.worktrees, .claude/worktrees) that sort before the repository.
            // A bare repository has no main worktree, so it keeps the candidate it was found through.
            let mainRoot = entries.first(where: \.isMainWorktree)?.path ?? group.topLevel
            repositories.append(RepositoryRecord(
                id: StableID.make(mainRoot.path),
                repositoryName: mainRoot.lastPathComponent,
                root: mainRoot,
                worktrees: worktrees.sorted { $0.path.path < $1.path.path }
            ))
            progress?(repositories.count)
        }

        return GitDiscoveryResult(repositories: repositories.sorted { $0.root.path < $1.root.path }, failures: failures)
    }

    public func mergedBranchNames(at repository: URL, base: String = "main") throws -> [String] {
        let output = try runner.run(arguments: ["branch", "--merged", base, "--format=%(refname:short)"], at: repository)
        return output.split(whereSeparator: \.isNewline).map(String.init).filter { $0 != base }
    }

    // MARK: - Git

    /// The repository's common Git directory (shared by all its worktrees) and the candidate's top level.
    private func repositoryIdentity(of candidate: URL) throws -> (commonDirectory: String, topLevel: URL) {
        let result = try runner.execute(["rev-parse", "--git-common-dir", "--show-toplevel"], at: candidate)
        guard result.status == 0 else { throw GitEngineError.commandFailed(Self.detail(of: result)) }
        let lines = result.stdout.split(separator: "\n").map(String.init)
        guard lines.count == 2 else {
            throw GitEngineError.commandFailed("Git didn’t report a repository for this folder.")
        }
        let commonDirectory = lines[0].hasPrefix("/")
            ? URL(fileURLWithPath: lines[0])
            : candidate.appendingPathComponent(lines[0])
        let topLevel = URL(fileURLWithPath: lines[1], isDirectory: true)
        // A `.git` Git doesn't accept makes it walk up to an enclosing repository; that one isn't this folder.
        guard CanonicalPath.of(topLevel).path == CanonicalPath.of(candidate).path else {
            throw GitEngineError.commandFailed("Git doesn’t recognize this folder’s .git as a working tree.")
        }
        return (CanonicalPath.of(commonDirectory).path, topLevel)
    }

    private func listWorktrees(at topLevel: URL) throws -> [WorktreeListEntry] {
        let result = try runner.execute(["worktree", "list", "--porcelain", "-z"], at: topLevel)
        guard result.status == 0 else { throw GitEngineError.commandFailed(Self.detail(of: result)) }
        return WorktreeListParser.parse(result.stdout)
    }

    /// Clean or dirty only when `status` answers; anything else is unknown, never clean.
    private func workingState(of worktree: URL) -> GitWorkingState {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: worktree.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return .unknown(reason: "Worktree folder is missing")
        }
        do {
            let result = try runner.execute(["status", "--porcelain=v1", "-z", "--untracked-files=normal"], at: worktree)
            guard result.status == 0 else {
                return .unknown(reason: "Git couldn’t read this worktree’s changes: \(Self.detail(of: result))")
            }
            return result.stdout.isEmpty ? .clean : .dirty
        } catch {
            return .unknown(reason: error.localizedDescription)
        }
    }

    private static func detail(of result: GitResult) -> String {
        let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return stderr.isEmpty ? "Git exited with status \(result.status)." : stderr
    }

    private static func gitFailure(at path: URL, _ error: any Error) -> GitDiscoveryFailure {
        GitDiscoveryFailure(
            path: path,
            kind: .gitFailed,
            message: "Git couldn’t read this repository, so it was skipped. \(error.localizedDescription)"
        )
    }

    // MARK: - File system

    private func repositoryRoots(
        in root: URL,
        isCancelled: () -> Bool
    ) throws -> (candidates: [URL], failures: [GitDiscoveryFailure]) {
        let fileManager = FileManager.default
        let skipList = ScanSkipList(scanRoot: root)
        var roots: [URL] = []
        guard (try? root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
            throw GitEngineError.unreadableRoot(root)
        }
        if !skipList.isHome(root), fileManager.fileExists(atPath: root.appendingPathComponent(".git").path) {
            roots.append(root.standardizedFileURL)
        }
        let failures = EnumerationFailures()
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsPackageDescendants],
            errorHandler: { url, error in
                failures.record(url, error)
                return true
            }
        ) else {
            throw GitEngineError.unreadableRoot(root)
        }
        var finished = false
        while !finished {
            // Temporary Foundation objects are released entry by entry: a home folder holds millions of files.
            try autoreleasepool {
                guard let item = enumerator.nextObject() as? URL else {
                    finished = true
                    return
                }
                if isCancelled() { throw CancellationError() }
                let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                if values?.isSymbolicLink == true {
                    enumerator.skipDescendants()
                    return
                }

                if item.lastPathComponent == ".git" {
                    let repository = item.deletingLastPathComponent().standardizedFileURL
                    if !roots.contains(repository), !skipList.isHome(repository) { roots.append(repository) }
                    enumerator.skipDescendants()
                    return
                }

                if values?.isDirectory == true,
                   Self.skippedDirectoryNames.contains(item.lastPathComponent.lowercased()) || skipList.shouldSkip(item) {
                    enumerator.skipDescendants()
                }
            }
        }
        return (roots.sorted { $0.path < $1.path }, failures.all)
    }

    private func isWithin(_ path: URL, boundary: URL) -> Bool {
        let path = CanonicalPath.of(path).pathComponents
        let boundary = boundary.pathComponents
        return path.count >= boundary.count && Array(path.prefix(boundary.count)) == boundary
    }

    /// Keeps the first entry for each path, so a duplicated path can never crash or double-inspect.
    private static func uniqued(_ entries: [WorktreeListEntry]) -> [WorktreeListEntry] {
        var seen: Set<String> = []
        return entries.filter { seen.insert(CanonicalPath.of($0.path).path).inserted }
    }

    private static let skippedDirectoryNames: Set<String> = [
        ".git", ".svn", ".hg", "node_modules", ".next", ".nuxt", ".svelte-kit", ".turbo",
        ".parcel-cache", ".vite", ".angular", "dist", "build", "out", "coverage", "storybook-static",
        ".cache", "deriveddata", "pods", ".build", "target", "vendor", "tmp"
    ]
}

/// Folders the discovery enumerator could not open.
private final class EnumerationFailures {
    private(set) var all: [GitDiscoveryFailure] = []

    func record(_ url: URL, _ error: any Error) {
        if Self.isPermissionError(error) {
            all.append(GitDiscoveryFailure(
                path: url,
                kind: .permissionDenied,
                message: "BranchSpace doesn’t have permission to read this folder, so it was skipped."
            ))
        } else {
            all.append(GitDiscoveryFailure(
                path: url,
                kind: .unreadable,
                message: "BranchSpace couldn’t read this folder, so it was skipped. \(error.localizedDescription)"
            ))
        }
    }

    private static func isPermissionError(_ error: any Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == NSFileReadNoPermissionError { return true }
        if error.domain == NSPOSIXErrorDomain, error.code == Int(EACCES) || error.code == Int(EPERM) { return true }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? any Error { return isPermissionError(underlying) }
        return false
    }
}

/// Resolves symlinks (such as `/var` → `/private/var`) the way Git reports paths. For a path that no longer
/// exists, the longest existing ancestor is resolved and the missing components are appended.
enum CanonicalPath {
    static func of(_ url: URL) -> URL {
        var existing = url.standardizedFileURL
        var missingComponents: [String] = []
        while true {
            if let resolved = realpath(existing.path, nil) {
                defer { free(resolved) }
                var canonical = URL(fileURLWithPath: String(cString: resolved))
                for component in missingComponents.reversed() {
                    canonical.appendPathComponent(component)
                }
                return canonical
            }
            let parent = existing.deletingLastPathComponent()
            guard parent.path != existing.path else { return url.standardizedFileURL }
            missingComponents.append(existing.lastPathComponent)
            existing = parent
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
