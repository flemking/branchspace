import Foundation
import Testing
@testable import SafetyEngine

@Suite("Active process detector")
struct ActiveProcessDetectorTests {
    @Test("an external process keeps a project locked")
    func detectsActiveProjectProcess() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-active-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let marker = root.appendingPathComponent("active.txt")
        FileManager.default.createFile(atPath: marker.path, contents: Data())
        defer { try? FileManager.default.removeItem(at: root) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "exec 3>\(marker.path); sleep 5"]
        process.currentDirectoryURL = root
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        defer {
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
        }

        Thread.sleep(forTimeInterval: 0.15)
        #expect(ActiveProcessDetector().isLocked(projectRoot: root))
    }
}
