import Foundation
import Testing
@testable import StorageEngine

@Suite("Storage engine")
struct StorageEngineTests {
    @Test("hard-linked files are counted once")
    func hardLinksAreDeduplicated() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-storage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let first = root.appendingPathComponent("first.bin")
        let second = root.appendingPathComponent("second.bin")
        let data = Data(repeating: 1, count: 4_096)
        try data.write(to: first)
        try FileManager.default.linkItem(at: first, to: second)

        let measurement = try StorageMeasurer().measure(root: root)

        #expect(measurement.logicalBytes >= 8_192)
        #expect(measurement.uniqueAllocatedBytes > 0)
        #expect(measurement.uniqueAllocatedBytes < measurement.logicalBytes)
        #expect(measurement.hardLinkCount == 1)
    }
}
