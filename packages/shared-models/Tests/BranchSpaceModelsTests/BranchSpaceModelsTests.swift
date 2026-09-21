import Foundation
import Testing
@testable import BranchSpaceModels

@Suite("BranchSpace domain models")
struct BranchSpaceModelsTests {
    @Test("package manager is inferred from the lockfile")
    func packageManagerInference() {
        #expect(PackageManager.infer(from: ["package-lock.json"]) == .npm)
        #expect(PackageManager.infer(from: ["pnpm-lock.yaml"]) == .pnpm)
        #expect(PackageManager.infer(from: ["yarn.lock"]) == .yarn)
        #expect(PackageManager.infer(from: ["bun.lockb"]) == .bun)
    }

    @Test("storage estimate reports Trash caveat for Basic cleanup")
    func storageEstimateDescription() {
        let estimate = StorageEstimate(
            logicalBytes: 10_000,
            allocatedBytes: 8_000,
            reclaimableBytes: 8_000,
            sharedBytes: 2_000,
            uncertainty: [.sharedPackageStore],
            mode: .trash
        )

        #expect(estimate.recoveryDescription.contains("Trash"))
        #expect(estimate.recoveryDescription.contains("8 KB"))
        #expect(estimate.recoveryDescription.contains("shared"))
    }
}
