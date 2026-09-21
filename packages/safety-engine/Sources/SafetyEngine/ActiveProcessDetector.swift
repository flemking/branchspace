import Foundation

public struct ActiveProcessDetector: Sendable {
    public init() {}

    public func isLocked(projectRoot: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-t", "+D", projectRoot.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        let ownProcessID = String(ProcessInfo.processInfo.processIdentifier)
        let activeProcessIDs = String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { $0 != ownProcessID } ?? []
        return !activeProcessIDs.isEmpty
    }
}
