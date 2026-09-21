import Foundation
import Testing
@testable import BranchSpacePersistence
@testable import BranchSpaceModels

@Suite("Persistence")
struct BranchSpacePersistenceTests {
    @Test("history round trips through SQLite")
    func historyRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-history-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }

        let store = try SQLiteStore(url: url)
        let receipt = CleanupReceipt(
            id: "receipt-1",
            projectID: "project-1",
            mode: .trash,
            createdAt: Date(timeIntervalSince1970: 100),
            paths: ["/Projects/BranchSpace/node_modules"],
            estimatedBytes: 1_024,
            status: .completed,
            wakeCommand: "pnpm install --frozen-lockfile --ignore-scripts"
        )
        try store.save(receipt: receipt)

        let loaded = try store.receipts()
        #expect(loaded.count == 1)
        #expect(loaded.first?.id == "receipt-1")
        #expect(loaded.first?.wakeCommand?.contains("ignore-scripts") == true)
    }

    @Test("versioned lifecycle records round trip through SQLite")
    func lifecycleRecordsRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-lifecycle-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }

        let store = try SQLiteStore(url: url)
        let root = URL(fileURLWithPath: "/Projects/BranchSpace")
        try store.save(scan: ScanSnapshot(root: root, scannedAt: Date(timeIntervalSince1970: 10), projectCount: 2, repositoryCount: 1))
        try store.save(manifest: CleanupManifest(receiptID: "receipt-1", projectID: "project-1", createdAt: Date(timeIntervalSince1970: 11), paths: ["/Projects/BranchSpace/node_modules"]))
        try store.save(rule: SafetyRuleRecord(name: "Build outputs", generatedNames: ["dist"]))
        try store.save(schedule: ScanScheduleRecord(root: root, intervalSeconds: 86_400))
        try store.save(entitlement: OfflineEntitlementRecord(id: "license-1", payload: Data("signed".utf8)))

        #expect(try store.scans().first?.projectCount == 2)
        #expect(try store.manifests().first?.paths == ["/Projects/BranchSpace/node_modules"])
        #expect(try store.rules().first?.generatedNames == ["dist"])
        #expect(try store.schedules().first?.intervalSeconds == 86_400)
        #expect(try store.entitlements().first?.payload == Data("signed".utf8))
    }
}
