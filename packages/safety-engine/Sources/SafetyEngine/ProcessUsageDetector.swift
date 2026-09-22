import Darwin
import Foundation
import BranchSpaceModels

/// A running process whose working directory lies inside a project.
public struct ProcessUsage: Sendable, Equatable {
    public let pid: Int32
    /// The short process name, e.g. "node".
    public let name: String
    /// The process's canonical working directory.
    public let workingDirectory: String

    public init(pid: Int32, name: String, workingDirectory: String) {
        self.pid = pid
        self.name = name
        self.workingDirectory = workingDirectory
    }
}

/// Whether anything is running in a project.
public enum ProjectUsage: Sendable, Equatable {
    /// Every process was inspected and none works in the project.
    case free
    /// These processes work in the project (their working directory is the root or beneath it).
    case inUse([ProcessUsage])
    /// BranchSpace couldn't tell. Callers must treat this like `.inUse`: block, and show `reason`.
    case unknown(reason: String)
}

/// Finds the processes working inside project folders, with one sweep of this user's processes per call.
///
/// It fails closed: when the processes can't be listed, a project's folder can't be resolved, or some processes
/// can't be inspected, the affected projects are `.unknown` — never `.free`. BranchSpace itself and every ancestor
/// of it (the shell that launched the CLI, for instance) are ignored, so running from inside a project doesn't lock it.
public struct ProcessUsageDetector: Sendable {
    static let listingFailedReason = "Couldn't list running processes, so BranchSpace can't confirm this project is idle."
    static let unresolvedRootReason = "Couldn't resolve this project's folder, so BranchSpace can't confirm this project is idle."

    private let source: any ProcessSource
    private let ownPID: Int32

    public init() {
        self.init(source: LibprocProcessSource(), ownPID: getpid())
    }

    init(source: any ProcessSource, ownPID: Int32) {
        self.source = source
        self.ownPID = ownPID
    }

    /// One sweep of this user's processes, mapped onto the given project roots.
    ///
    /// The result holds an entry for every root, keyed by the URL exactly as passed in.
    public func usage(for projectRoots: [URL]) -> [URL: ProjectUsage] {
        ThreadDiagnostics.assertOffMain("ProcessUsageDetector.usage(for:)")
        guard !projectRoots.isEmpty else { return [:] }
        let excluded = ProcessAncestry.selfAndAncestors(of: ownPID) { source.parentPID(of: $0) }

        guard let snapshot = source.takeSnapshot() else {
            return Self.everyRoot(projectRoots, is: .unknown(reason: Self.listingFailedReason))
        }
        let others = snapshot.processes.filter { !excluded.contains($0.pid) }
        // A user session always runs more than BranchSpace and its ancestors. A listing that shows nothing else
        // (as a sandbox that hides other processes would) can't prove a project idle.
        guard !others.isEmpty else {
            return Self.everyRoot(projectRoots, is: .unknown(reason: Self.listingFailedReason))
        }
        let othersWithComponents = others.map { (process: $0, components: Self.components(of: $0.workingDirectory)) }

        var results: [URL: ProjectUsage] = [:]
        for root in projectRoots {
            guard let canonicalRoot = CanonicalPath.resolve(root.path) else {
                results[root] = .unknown(reason: Self.unresolvedRootReason)
                continue
            }
            let rootComponents = Self.components(of: canonicalRoot)
            let users = othersWithComponents
                .filter { $0.components.starts(with: rootComponents) }
                .map(\.process)

            if !users.isEmpty {
                results[root] = .inUse(users)
            } else if snapshot.uninspectableCount > 0 {
                results[root] = .unknown(reason: Self.uninspectableReason(count: snapshot.uninspectableCount))
            } else {
                results[root] = .free
            }
        }
        return results
    }

    static func uninspectableReason(count: Int) -> String {
        let processes = count == 1 ? "1 running process" : "\(count) running processes"
        return "Couldn't inspect \(processes), so BranchSpace can't confirm this project is idle."
    }

    private static func everyRoot(_ roots: [URL], is usage: ProjectUsage) -> [URL: ProjectUsage] {
        Dictionary(roots.map { ($0, usage) }, uniquingKeysWith: { first, _ in first })
    }

    /// Path components of a canonical absolute path, so `/a/proj2` never counts as inside `/a/proj`.
    private static func components(of canonicalPath: String) -> [Substring] {
        canonicalPath.split(separator: "/", omittingEmptySubsequences: true)
    }
}

/// Which processes are BranchSpace itself or one of its ancestors.
enum ProcessAncestry {
    /// `pid` plus every ancestor reachable through `parentOf`, stopping at launchd (pid 1, excluded), at an unknown
    /// parent, or on a cycle.
    static func selfAndAncestors(of pid: Int32, parentOf: (Int32) -> Int32?) -> Set<Int32> {
        var chain: Set<Int32> = []
        var current: Int32? = pid
        while let candidate = current, candidate > 1, chain.insert(candidate).inserted {
            current = parentOf(candidate)
        }
        return chain
    }
}

/// `realpath(3)` for comparing paths: the kernel reports `/private/var/...` where `URL`s often say `/var/...`.
enum CanonicalPath {
    static func resolve(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
