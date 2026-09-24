import Darwin
import Foundation

/// Memory that has spilled onto the disk. Read-only: BranchSpace explains it, it never touches it.
///
/// When apps need more memory than the Mac has, macOS writes the overflow to swap files in `/System/Volumes/VM`,
/// which share the disk's free space. They grow in 1 GB steps during memory peaks and usually stay until a restart.
public struct SystemMemorySnapshot: Equatable, Sendable {
    /// Swap in use, from `vm.swapusage`.
    public let swapUsedBytes: UInt64
    /// What the swap files occupy on disk (it can exceed what's in use: files aren't shrunk right away).
    public let swapFileBytes: UInt64
    public let swapFileCount: Int
    /// The hibernation image macOS keeps for deep sleep.
    public let sleepImageBytes: UInt64
    public let physicalMemoryBytes: UInt64
    public let pressure: Pressure
    /// The apps using the most memory, largest first.
    public let topApps: [AppMemory]

    public enum Pressure: String, Sendable { case normal, warning, critical, unknown }

    public struct AppMemory: Equatable, Sendable, Identifiable {
        public var id: String { name }
        public let name: String
        public let residentBytes: UInt64
        public let processCount: Int
    }

    /// Everything memory costs on disk right now.
    public var onDiskBytes: UInt64 { swapFileBytes + sleepImageBytes }

    /// Roughly what a restart gives back: the swap files (the sleep image stays).
    public var reclaimableByRestartBytes: UInt64 { swapFileBytes }

    public init(swapUsedBytes: UInt64, swapFileBytes: UInt64, swapFileCount: Int, sleepImageBytes: UInt64,
                physicalMemoryBytes: UInt64, pressure: Pressure, topApps: [AppMemory]) {
        self.swapUsedBytes = swapUsedBytes
        self.swapFileBytes = swapFileBytes
        self.swapFileCount = swapFileCount
        self.sleepImageBytes = sleepImageBytes
        self.physicalMemoryBytes = physicalMemoryBytes
        self.pressure = pressure
        self.topApps = topApps
    }
}

public enum SystemMemory {
    public static let swapFolder = URL(fileURLWithPath: "/System/Volumes/VM", isDirectory: true)
    public static let sleepImage = URL(fileURLWithPath: "/private/var/vm/sleepimage")

    public static func snapshot(topAppCount: Int = 6) -> SystemMemorySnapshot {
        let swapFiles = (try? FileManager.default.contentsOfDirectory(at: swapFolder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]))?
            .filter { $0.lastPathComponent.hasPrefix("swapfile") } ?? []
        return SystemMemorySnapshot(
            swapUsedBytes: swapUsed(),
            swapFileBytes: swapFiles.reduce(0) { $0 + allocatedSize($1) },
            swapFileCount: swapFiles.count,
            sleepImageBytes: allocatedSize(sleepImage),
            physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory,
            pressure: pressure(),
            topApps: topApps(limit: topAppCount)
        )
    }

    static func swapUsed() -> UInt64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return 0 }
        return usage.xsu_used
    }

    static func pressure() -> SystemMemorySnapshot.Pressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .unknown }
        switch level {
        case 1: return .normal
        case 2: return .warning
        case 4: return .critical
        default: return .unknown
        }
    }

    static func allocatedSize(_ url: URL) -> UInt64 {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return 0 }
        return UInt64(max(0, info.st_blocks)) * 512
    }

    /// Resident memory per app, grouping helper processes under their app bundle ("Google Chrome", not "Renderer").
    static func topApps(limit: Int) -> [SystemMemorySnapshot.AppMemory] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 32)
        let listed = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard listed > 0 else { return [] }
        var totals: [String: (bytes: UInt64, processes: Int)] = [:]
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        for pid in pids.prefix(Int(listed)) where pid > 0 {
            var info = proc_taskinfo()
            let size = Int32(MemoryLayout<proc_taskinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { continue }
            guard proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count)) > 0 else { continue }
            let name = appName(forExecutable: String(cString: pathBuffer))
            let current = totals[name] ?? (0, 0)
            totals[name] = (current.bytes + info.pti_resident_size, current.processes + 1)
        }
        return totals
            .map { SystemMemorySnapshot.AppMemory(name: $0.key, residentBytes: $0.value.bytes, processCount: $0.value.processes) }
            .sorted { $0.residentBytes > $1.residentBytes }
            .prefix(limit)
            .map { $0 }
    }

    /// The outermost `.app` in the path ("Google Chrome"), or the executable's name.
    static func appName(forExecutable path: String) -> String {
        let components = path.split(separator: "/")
        if let app = components.first(where: { $0.hasSuffix(".app") }) {
            return String(app.dropLast(4))
        }
        return components.last.map(String.init) ?? path
    }
}
