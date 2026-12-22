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
    /// What it was started with. A script's own path is only here: its executable is `node` or `python`.
    public let arguments: [String]

    public init(pid: Int32, name: String, appName: String?, executablePath: String, arguments: [String] = []) {
        self.pid = pid
        self.name = name
        self.appName = appName
        self.executablePath = executablePath
        self.arguments = arguments
    }

    /// Whether it runs from `path` or something inside it: its executable, or the script it was given.
    func runs(from path: String) -> Bool {
        ([executablePath] + arguments).contains { $0 == path || $0.hasPrefix(path + "/") }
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
        var arguments = [UInt8](repeating: 0, count: Self.argumentLimit())
        var result: [RunningProcess] = []
        for pid in pids.prefix(Int(listed)) where pid > 0 {
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { continue }
            let path = String(cString: buffer)
            let name = (path as NSString).lastPathComponent
            let app = path.split(separator: "/").first { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
            result.append(RunningProcess(pid: pid, name: name, appName: app, executablePath: path,
                                         arguments: Self.arguments(of: pid, buffer: &arguments)))
        }
        return result
    }

    private static func argumentLimit() -> Int {
        var name = [CTL_KERN, KERN_ARGMAX]
        var limit: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctl(&name, 2, &limit, &size, nil, 0) == 0 && limit > 0 ? Int(limit) : 1 << 20
    }

    /// The process's arguments. Empty when macOS won't say (another user's process).
    private static func arguments(of pid: pid_t, buffer: inout [UInt8]) -> [String] {
        var name = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = buffer.count
        guard sysctl(&name, 3, &buffer, &size, nil, 0) == 0 else { return [] }
        return parseArguments(buffer.prefix(size))
    }

    /// `KERN_PROCARGS2`: the argument count, the executable's path, padding zeros, then each argument ended by a zero
    /// (and then the environment, which is left out).
    static func parseArguments(_ bytes: ArraySlice<UInt8>) -> [String] {
        let header = MemoryLayout<Int32>.size
        guard bytes.count > header else { return [] }
        let count = bytes.prefix(header).reversed().reduce(0) { $0 << 8 | Int($1) }
        let rest = bytes.dropFirst(header)
        guard count > 0, let pathEnd = rest.firstIndex(of: 0) else { return [] }
        return rest[pathEnd...].drop { $0 == 0 }
            .split(separator: 0, maxSplits: count, omittingEmptySubsequences: false)
            .prefix(count)
            .map { String(decoding: $0, as: UTF8.self) }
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
        guard let processes = source.processes() else { return Self.unlisted }
        return Self.check(names: names, paths: paths, processes: processes)
    }

    static let unlisted = Verdict.unknown("BranchSpace couldn't check which apps are running, so it won't change anything.")

    /// The same check against a list already read, for looking at many targets or items at once.
    public static func check(names: [String], paths: [URL], processes: [RunningProcess]) -> Verdict {
        if let match = user(names: names, paths: [], processes: processes) {
            return .inUse("\(match.appName ?? match.name) is running. Quit it, then try again.")
        }
        if let match = user(names: [], paths: paths, processes: processes) {
            return .inUse("\(match.appName ?? match.name) is running from here. Quit it, then try again.")
        }
        return .free
    }

    /// The process that blocks, or nil when nothing does.
    public static func user(names: [String], paths: [URL], processes: [RunningProcess]) -> RunningProcess? {
        let wanted = Set(names.map { $0.lowercased() })
        let roots = paths.map(\.standardizedFileURL.path)
        return processes.first { wanted.contains($0.name.lowercased()) || $0.appName.map { wanted.contains($0.lowercased()) } == true }
            ?? processes.first { process in roots.contains { process.runs(from: $0) } }
    }
}
