import Darwin

/// One sweep of this user's processes.
struct ProcessSnapshot: Sendable, Equatable {
    /// Every process whose working directory could be read, with that directory canonicalized.
    var processes: [ProcessUsage]
    /// Processes that were listed but couldn't be inspected (for example `EPERM`). Exited processes aren't counted.
    var uninspectableCount: Int
}

/// Where `ProcessUsageDetector` gets its process facts. Tests substitute a fake.
protocol ProcessSource: Sendable {
    /// Lists and inspects this user's processes. Nil when the processes can't be listed at all.
    func takeSnapshot() -> ProcessSnapshot?
    /// The parent of `pid`, or nil when it can't be read.
    func parentPID(of pid: Int32) -> Int32?
}

/// Reads processes straight from the kernel through libproc: no subprocess, no tree walk, no waiting on output.
struct LibprocProcessSource: ProcessSource {
    func takeSnapshot() -> ProcessSnapshot? {
        guard let pids = listUserProcesses() else { return nil }

        var processes: [ProcessUsage] = []
        var uninspectableCount = 0
        for pid in pids {
            switch workingDirectory(of: pid) {
            case .exited:
                continue
            case .uninspectable:
                uninspectableCount += 1
            case .noDirectory:
                continue
            case .directory(let path):
                processes.append(ProcessUsage(
                    pid: pid,
                    name: name(of: pid),
                    workingDirectory: CanonicalPath.resolve(path) ?? path
                ))
            }
        }
        return ProcessSnapshot(processes: processes, uninspectableCount: uninspectableCount)
    }

    func parentPID(of pid: Int32) -> Int32? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Int32(bitPattern: info.pbi_ppid)
    }

    /// The pids of this user's processes, or nil when the kernel won't list them.
    private func listUserProcesses() -> [Int32]? {
        let type = UInt32(PROC_UID_ONLY)
        let uid = UInt32(getuid())
        return Self.listPIDs { buffer in
            guard let buffer else { return proc_listpids(type, uid, nil, 0) }
            return proc_listpids(type, uid, buffer.baseAddress, Int32(buffer.count))
        }
    }

    /// The sizing/retry logic behind `listUserProcesses`, factored out so it can be exercised with a fake
    /// `proc_listpids`-like closure in tests.
    ///
    /// `list(nil)` is a sizing call: it returns the bytes needed to hold every matching pid. `list(buffer)` fills
    /// `buffer` with pids and returns the bytes actually written, capped at `buffer.count` by the kernel.
    ///
    /// `proc_listpids` caps its return at the buffer size and gives no truncation signal: if more pids exist than
    /// fit, the buffer fills to exactly its capacity and the tail of the real list is silently dropped. That exact-fill
    /// is treated as a strong signal of possible truncation, so this retries with a doubled buffer, up to
    /// `maxAttempts` fill attempts. If the buffer is still exactly full after every retry, this returns nil — the
    /// same signal already used for "listing failed" — rather than silently hand back a truncated list. Fail closed:
    /// any doubt here must not look like a clean listing to `ProcessUsageDetector`.
    static func listPIDs(maxAttempts: Int = 3, list: (UnsafeMutableRawBufferPointer?) -> Int32) -> [pid_t]? {
        let neededBytes = list(nil)
        guard neededBytes > 0 else { return nil }

        // Leave room for processes started between the sizing call and the first fill call.
        var capacity = Int(neededBytes) / MemoryLayout<pid_t>.stride + 64

        for attempt in 0..<max(maxAttempts, 1) {
            var pids = [pid_t](repeating: 0, count: capacity)
            let filledBytes = pids.withUnsafeMutableBytes { buffer in list(buffer) }
            guard filledBytes > 0 else { return nil }

            let filledToCapacity = Int(filledBytes) >= capacity * MemoryLayout<pid_t>.stride
            if filledToCapacity {
                if attempt < maxAttempts - 1 {
                    capacity *= 2
                    continue
                }
                // Still exactly full after every retry: can't rule out truncation. Fail closed.
                return nil
            }
            let count = min(Int(filledBytes) / MemoryLayout<pid_t>.stride, capacity)
            return Array(pids.prefix(count).filter { $0 > 0 })
        }
        return nil
    }

    private enum WorkingDirectoryResult {
        case exited
        case uninspectable
        case noDirectory
        case directory(String)
    }

    private func workingDirectory(of pid: Int32) -> WorkingDirectoryResult {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        errno = 0
        let written = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size)
        guard written == size else {
            return errno == ESRCH ? .exited : .uninspectable
        }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.isEmpty ? .noDirectory : .directory(path)
    }

    private func name(of pid: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: 2 * Int(MAXCOMLEN) + 1)
        if proc_name(pid, &buffer, UInt32(buffer.count)) > 0 {
            return Self.string(fromNullTerminated: buffer)
        }
        var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        if proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count)) > 0 {
            let path = Self.string(fromNullTerminated: pathBuffer)
            return path.split(separator: "/").last.map(String.init) ?? path
        }
        return "unknown process"
    }

    private static func string(fromNullTerminated buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
