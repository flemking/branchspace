import Foundation
import BranchSpaceModels
import GitEngine
import StorageEngine
import SafetyEngine

public struct ScanResult: Codable, Equatable, Sendable {
    public let root: URL
    public let scannedAt: Date
    public let repositories: [RepositoryRecord]
    public let projects: [ProjectRecord]
    public let issues: [ScanIssue]

    public init(
        root: URL,
        scannedAt: Date,
        repositories: [RepositoryRecord],
        projects: [ProjectRecord],
        issues: [ScanIssue] = []
    ) {
        self.root = root
        self.scannedAt = scannedAt
        self.repositories = repositories
        self.projects = projects
        self.issues = issues
    }
}

public struct ScanProgress: Equatable, Sendable {
    public enum Phase: String, Sendable {
        case discovering
        case measuring
        case completed
    }

    public let phase: Phase
    public let discoveredRepositories: Int
    public let totalRepositories: Int
    public let measuredProjects: Int
    public let totalProjects: Int
    public let currentLocation: URL?
    public let repositories: [RepositoryRecord]
    public let latestProject: ProjectRecord?
    public let issueCount: Int

    public init(
        phase: Phase,
        discoveredRepositories: Int,
        totalRepositories: Int,
        measuredProjects: Int,
        totalProjects: Int,
        currentLocation: URL? = nil,
        repositories: [RepositoryRecord] = [],
        latestProject: ProjectRecord? = nil,
        issueCount: Int = 0
    ) {
        self.phase = phase
        self.discoveredRepositories = discoveredRepositories
        self.totalRepositories = totalRepositories
        self.measuredProjects = measuredProjects
        self.totalProjects = totalProjects
        self.currentLocation = currentLocation
        self.repositories = repositories
        self.latestProject = latestProject
        self.issueCount = issueCount
    }
}

public enum ScannerError: Error, LocalizedError, Sendable {
    case rootDoesNotExist(URL)
    case rootUnreadable(URL)

    public var errorDescription: String? {
        switch self {
        case .rootDoesNotExist(let url): return "The selected scan folder does not exist: \(url.path)"
        case .rootUnreadable(let url):
            return "BranchSpace can’t read \(url.lastPathComponent). Allow access when macOS asks, then choose the folder again."
        }
    }
}

public struct ProjectScanner: Sendable {
    private let gitDiscoverer: GitRepositoryDiscoverer
    private let storageMeasurer: StorageMeasurer
    private let gitTracking: any GitTrackingProviding

    public init(
        gitDiscoverer: GitRepositoryDiscoverer = GitRepositoryDiscoverer(),
        storageMeasurer: StorageMeasurer = StorageMeasurer(),
        gitTracking: any GitTrackingProviding = GitCLITrackingProvider()
    ) {
        self.gitDiscoverer = gitDiscoverer
        self.storageMeasurer = storageMeasurer
        self.gitTracking = gitTracking
    }

    /// Scans `root` for repositories and projects and measures them.
    ///
    /// `isCancelled` is passed down to discovery and every storage walk and checked in each of their loops; once it
    /// returns true the scan throws `CancellationError` and returns nothing, not even a partial result.
    public func scan(
        root: URL,
        isCancelled: @escaping @Sendable () -> Bool = { false },
        progress: (@Sendable (ScanProgress) -> Void)? = nil
    ) throws -> ScanResult {
        if isCancelled() { throw CancellationError() }
        let root = root.standardizedFileURL
        guard FileManager.default.fileExists(atPath: root.path) else { throw ScannerError.rootDoesNotExist(root) }
        do {
            _ = try FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: []
            )
        } catch {
            throw ScannerError.rootUnreadable(root)
        }

        progress?(ScanProgress(
            phase: .discovering,
            discoveredRepositories: 0,
            totalRepositories: 0,
            measuredProjects: 0,
            totalProjects: 0,
            currentLocation: root,
            repositories: []
        ))
        let discovery = try gitDiscoverer.discover(in: root, isCancelled: isCancelled) { discovered in
            progress?(ScanProgress(
                phase: .discovering,
                discoveredRepositories: discovered,
                totalRepositories: 0,
                measuredProjects: 0,
                totalProjects: 0,
                currentLocation: root
            ))
        }
        let repositories = discovery.repositories
        let repositoryProjectCount = repositories.reduce(0) { $0 + $1.worktrees.count }
        progress?(ScanProgress(
            phase: .measuring,
            discoveredRepositories: repositories.count,
            totalRepositories: repositories.count,
            measuredProjects: 0,
            totalProjects: repositoryProjectCount,
            currentLocation: root,
            repositories: repositories
        ))
        var projects: [ProjectRecord] = []
        var issues: [ScanIssue] = discovery.failures.map { ScanIssue(path: $0.path, kind: $0.kind, message: $0.message) }

        for repository in repositories {
            for worktree in repository.worktrees {
                if isCancelled() { throw CancellationError() }
                if !FileManager.default.fileExists(atPath: worktree.path.path) {
                    issues.append(ScanIssue(
                        path: worktree.path,
                        kind: .staleWorktree,
                        message: "This Git worktree is no longer present on disk. It was skipped and no files were changed."
                    ))
                } else {
                    do {
                        projects.append(try projectRecord(
                            path: worktree.path,
                            repositoryName: repository.repositoryName,
                            branchName: worktree.branchName,
                            isGitWorktree: true,
                            gitState: worktree.gitState,
                            isCancelled: isCancelled
                        ))
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        issues.append(ScanIssue(path: worktree.path, kind: .unreadable, message: error.localizedDescription))
                    }
                }
                progress?(ScanProgress(
                    phase: .measuring,
                    discoveredRepositories: repositories.count,
                    totalRepositories: repositories.count,
                    measuredProjects: projects.count,
                    totalProjects: repositoryProjectCount,
                    currentLocation: worktree.path,
                    repositories: repositories,
                    latestProject: projects.last,
                    issueCount: issues.count
                ))
            }
        }

        if projects.isEmpty, !ScanSkipList(scanRoot: root).isHome(root), isProjectRoot(root) {
            do {
                projects.append(try projectRecord(path: root, repositoryName: root.lastPathComponent, branchName: "Local project", isGitWorktree: false, gitState: Self.notAGitWorkingTree, isCancelled: isCancelled))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                issues.append(ScanIssue(path: root, kind: .unreadable, message: error.localizedDescription))
            }
            progress?(ScanProgress(
                phase: .measuring,
                discoveredRepositories: repositories.count,
                totalRepositories: repositories.count,
                measuredProjects: projects.count,
                totalProjects: 1,
                currentLocation: root,
                repositories: repositories,
                latestProject: projects.last,
                issueCount: issues.count
            ))
        }

        if projects.isEmpty {
            let children = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
            let skipList = ScanSkipList(scanRoot: root)
            for child in children where (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                if isCancelled() { throw CancellationError() }
                if !skipList.shouldSkip(child), isProjectRoot(child) {
                    do {
                        projects.append(try projectRecord(path: child, repositoryName: child.lastPathComponent, branchName: "Local project", isGitWorktree: false, gitState: Self.notAGitWorkingTree, isCancelled: isCancelled))
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        issues.append(ScanIssue(path: child, kind: .unreadable, message: error.localizedDescription))
                    }
                }
            }
            progress?(ScanProgress(
                phase: .measuring,
                discoveredRepositories: repositories.count,
                totalRepositories: repositories.count,
                measuredProjects: projects.count,
                totalProjects: max(projects.count, 1),
                currentLocation: root,
                repositories: repositories,
                latestProject: projects.last,
                issueCount: issues.count
            ))
        }

        if isCancelled() { throw CancellationError() }
        let sortedProjects = projects.sorted { $0.path.path < $1.path.path }
        progress?(ScanProgress(
            phase: .completed,
            discoveredRepositories: repositories.count,
            totalRepositories: repositories.count,
            measuredProjects: sortedProjects.count,
            totalProjects: sortedProjects.count,
            currentLocation: root,
            repositories: repositories,
            latestProject: sortedProjects.last,
            issueCount: issues.count
        ))
        return ScanResult(root: root, scannedAt: Date(), repositories: repositories, projects: sortedProjects, issues: issues)
    }

    private static let notAGitWorkingTree: GitWorkingState = .unknown(reason: "Not a Git working tree")

    private func projectRecord(
        path: URL,
        repositoryName: String,
        branchName: String,
        isGitWorktree: Bool,
        gitState: GitWorkingState,
        isCancelled: @Sendable () -> Bool
    ) throws -> ProjectRecord {
        let files = try FileManager.default.contentsOfDirectory(at: path, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey], options: [])
        let filenames = files.map(\.lastPathComponent)
        let packageManager = PackageManager.infer(from: filenames)
        let measurement = try storageMeasurer.measure(root: path, isCancelled: isCancelled)
        let classifier = GeneratedDataClassifier(projectRoot: path, gitProvider: gitTracking)
        // Generated folders of sub-projects (a Tauri app's `src-tauri/target`, a monorepo's `frontend/node_modules`) too.
        let generatedItems = classifier.classify(entries: files, measurement: measurement)
            + (try classifier.classifyNested(
                subprojects: SubprojectFinder().find(in: path, isCancelled: isCancelled),
                measurer: storageMeasurer,
                isCancelled: isCancelled
            ))
        let eligibleItems = generatedItems.filter(\.isEligible)
        let generatedPaths = eligibleItems.map { path.appendingPathComponent($0.relativePath, isDirectory: true) }
        let generatedBytes = eligibleItems.reduce(UInt64(0)) { $0 + $1.bytes }
        var storageUncertainty: [StorageUncertainty] = measurement.allocatedSizeWasUnavailable ? [.allocatedSizeUnavailable] : []
        // Some rebuildable files share blocks with APFS clones; the recoverable figure already leaves those out.
        if measurement.generatedCloneSharedBytes > 0 { storageUncertainty.append(.apfsSharing) }
        if packageManager == .pnpm && measurement.hardLinkCount > 0 {
            storageUncertainty.append(.sharedPackageStore)
        }
        // Only eligible items are skipped, so tracked or unverifiable folders still count as source activity.
        let lastActivity = try latestSourceActivity(
            in: path,
            excluding: Set(eligibleItems.map { ($0.relativePath as NSString).lastPathComponent.lowercased() }),
            isCancelled: isCancelled
        ) ?? Date.distantPast
        let age = Date().timeIntervalSince(lastActivity)
        let state: ProjectState
        if age < 7 * 24 * 60 * 60 {
            state = .active
        } else if age < 30 * 24 * 60 * 60 {
            state = .recent
        } else {
            state = .dormant
        }

        return ProjectRecord(
            id: stableID(path.path),
            repositoryName: repositoryName,
            branchName: branchName,
            path: path,
            packageManager: packageManager,
            lastSourceActivity: lastActivity,
            state: state,
            totalBytes: measurement.uniqueAllocatedBytes,
            reclaimableBytes: generatedBytes,
            generatedPaths: generatedPaths,
            isGitWorktree: isGitWorktree,
            logicalBytes: measurement.logicalBytes,
            allocatedBytes: measurement.uniqueAllocatedBytes,
            storageUncertainty: storageUncertainty,
            gitState: gitState,
            generatedItems: generatedItems
        )
    }

    private func isProjectRoot(_ root: URL) -> Bool {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return files.contains { $0.lowercased() == ".git" || ProjectMarkers.files.contains($0.lowercased()) }
    }

    private func latestSourceActivity(
        in root: URL,
        excluding generatedNames: Set<String>,
        isCancelled: @Sendable () -> Bool
    ) throws -> Date? {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [])
        let skipList = ScanSkipList(scanRoot: root)
        var latest: Date?
        var finished = false
        while !finished {
            // Temporary Foundation objects are released entry by entry, not when the whole project is done.
            try autoreleasepool {
                guard let item = enumerator?.nextObject() as? URL else {
                    finished = true
                    return
                }
                if isCancelled() { throw CancellationError() }
                let name = item.lastPathComponent.lowercased()
                guard let values = try? item.resourceValues(forKeys: keys) else { return }
                if values.isSymbolicLink == true {
                    enumerator?.skipDescendants()
                    return
                }
                if values.isDirectory == true, (name == ".git" || generatedNames.contains(name) || skipList.shouldSkip(item)) {
                    enumerator?.skipDescendants()
                    return
                }
                guard values.isDirectory != true else { return }
                if let date = values.contentModificationDate, latest.map({ date > $0 }) ?? true { latest = date }
            }
        }
        return latest
    }

    private func stableID(_ value: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in value.utf8 { hash ^= UInt64(byte); hash &*= 1099511628211 }
        return String(hash, radix: 16)
    }
}
