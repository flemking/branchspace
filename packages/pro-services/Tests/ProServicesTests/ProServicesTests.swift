import Foundation
import CryptoKit
import Testing
@testable import ProServices
@testable import BranchSpaceModels
@testable import SafetyEngine

@Suite("Pro services")
struct ProServicesTests {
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

    @Test("known local agent markers are detected")
    func detectsKnownAgent() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-agent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent(".cursor"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let detections = AgentDetector().detect(in: root)

        #expect(detections.map(\.provider) == [.cursor])
        #expect(detections.first?.confidence == .high)
    }

    @Test("dormant recommendations explain the storage opportunity")
    func recommendsDormantWorktree() {
        let project = ProjectRecord(
            id: "project-pro-1",
            repositoryName: "Webxify",
            branchName: "feature/payment-redesign",
            path: URL(fileURLWithPath: "/Projects/Webxify/payment"),
            packageManager: .pnpm,
            lastSourceActivity: Date(timeIntervalSinceNow: -(87 * 24 * 60 * 60)),
            state: .dormant,
            totalBytes: 10_000_000_000,
            reclaimableBytes: 8_400_000_000,
            isGitWorktree: true
        )

        let recommendation = RecommendationEngine().recommend(for: [project]).first

        #expect(recommendation?.kind == .dormantWorktree)
        #expect(recommendation?.explanation.contains("87 days") == true)
        #expect(recommendation?.explanation.contains("8.4 GB") == true)
    }

    @Test("recommendations explain agent and merged-branch signals")
    func recommendationContextSignals() {
        let agentProject = ProjectRecord(
            id: "agent-project",
            repositoryName: "Webxify",
            branchName: "agent-redesign",
            path: URL(fileURLWithPath: "/Projects/Webxify/agent-redesign"),
            packageManager: .npm,
            lastSourceActivity: Date(timeIntervalSinceNow: -(40 * 24 * 60 * 60)),
            state: .dormant,
            totalBytes: 2_000,
            reclaimableBytes: 1_000,
            isGitWorktree: true
        )
        let mergedProject = ProjectRecord(
            id: "merged-project",
            repositoryName: "Webxify",
            branchName: "feature/old",
            path: URL(fileURLWithPath: "/Projects/Webxify/old"),
            packageManager: .npm,
            lastSourceActivity: Date(timeIntervalSinceNow: -(20 * 24 * 60 * 60)),
            state: .recent,
            totalBytes: 2_000,
            reclaimableBytes: 1_000,
            isGitWorktree: true
        )

        let recommendations = RecommendationEngine().recommend(
            for: [agentProject, mergedProject],
            context: RecommendationContext(
                agentWorkspaceProjectIDs: [agentProject.id],
                mergedBranchProjectIDs: [mergedProject.id]
            )
        )

        #expect(recommendations.first(where: { $0.projectID == agentProject.id })?.kind == .agentWorkspace)
        #expect(recommendations.first(where: { $0.projectID == mergedProject.id })?.kind == .mergedBranch)
    }

    @Test("automation stays in the user's LaunchAgents directory")
    func launchAgentManifestIsUnprivileged() throws {
        let manifest = LaunchAgentManifest(label: "com.webxify.branchspace.scan", command: "/Applications/BranchSpace.app/Contents/MacOS/BranchSpaceApp")
        let data = try manifest.plistData()
        let text = String(data: data, encoding: .utf8) ?? ""

        #expect(text.contains("com.webxify.branchspace.scan"))
        #expect(text.contains("BranchSpaceApp"))
        #expect(manifest.installURL.path.contains("Library/LaunchAgents"))
    }

    @Test("feature gate keeps Pro actions behind a local entitlement")
    func featureGate() {
        let basic = ProFeatureGate(edition: .basic)
        let pro = ProFeatureGate(edition: .pro)

        #expect(basic.isEnabled(.automation) == false)
        #expect(pro.isEnabled(.automation))
        #expect(pro.isEnabled(.bulkHibernation))
    }

    @Test("lifetime Pro licenses validate offline with a signed payload")
    func verifiesLifetimeLicense() throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        let payload = Data("pro|customer-1|0".utf8)
        let license = SignedLicense(
            edition: "pro",
            customerID: "customer-1",
            expiresAt: nil,
            signature: try privateKey.signature(for: payload)
        )
        let verifier = try LicenseVerifier(publicKeyData: privateKey.publicKey.rawRepresentation)

        #expect(verifier.verify(license))
    }
}
