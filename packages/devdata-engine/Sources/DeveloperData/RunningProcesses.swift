import Darwin
import Foundation

/// One running process, as the in-use guard sees it.
public struct RunningProcess: Equatable, Sendable {
    public let pid: Int32
    /// The executable's file name ("uv", "Xcode").
    public let name: String
    /// The app bundle it belongs to ("Xcode"), when it lives in one.
    public let appName: String?
    public let executablePath: String

    public init(pid: Int32, name: String, appName: String?, executablePath: String) {
        self.pid = pid
        self.name = name
        self.appName = appName
        self.executablePath = executablePath
    }
}

/// Where the guard gets its process list. Tests substitute a fixed list.
public protocol RunningProcessSource: Sendable {
    /// Every process whose executable could be read, or nil when processes can't be listed at all.
    func processes() -> [RunningProcess]?
}

/// Reads the process list straight from the kernel through libproc.
public struct LibprocRunningProcesses: RunningProcessSource {
    public init() {}

    public func processes() -> [RunningProcess]? {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(count) + 32)
        let listed = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard listed > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        var result: [RunningProcess] = []
        for pid in pids.prefix(Int(listed)) where pid > 0 {
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { continue }
            let path = String(cString: buffer)
            let name = (path as NSString).lastPathComponent
            let app = path.split(separator: "/").first { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
            result.append(RunningProcess(pid: pid, name: name, appName: app, executablePath: path))
        }
        return result
    }
}

/// Whether something that's about to be cleaned is in use. Fails closed: if processes can't be listed, nothing is.
public struct InUseGuard: Sendable {
    public let source: RunningProcessSource
    public init(source: RunningProcessSource = LibprocRunningProcesses()) { self.source = source }

    public enum Verdict: Equatable, Sendable {
        case free
        case inUse(String)
        case unknown(String)

        public var blockingReason: String? {
            switch self {
            case .free: nil
            case .inUse(let reason), .unknown(let reason): reason
            }
        }
    }

    /// Blocks when a process named in `names` runs (by executable or app name, case-insensitively), or when any
    /// process runs from inside one of `paths`.
    public func check(names: [String], paths: [URL]) -> Verdict {
        guard let processes = source.processes() else {
            return .unknown("BranchSpace couldn't check which apps are running, so it won't change anything.")
        }
        let wanted = Set(names.map { $0.lowercased() })
        if let match = processes.first(where: { wanted.contains($0.name.lowercased()) || $0.appName.map { wanted.contains($0.lowercased()) } == true }) {
            return .inUse("\(match.appName ?? match.name) is running. Quit it, then try again.")
        }
        let roots = paths.map { $0.standardizedFileURL.path.hasSuffix("/") ? $0.standardizedFileURL.path : $0.standardizedFileURL.path + "/" }
        if let match = processes.first(where: { process in roots.contains { process.executablePath.hasPrefix($0) } }) {
            return .inUse("\(match.appName ?? match.name) is running from here. Quit it, then try again.")
        }
        return .free
    }
}
