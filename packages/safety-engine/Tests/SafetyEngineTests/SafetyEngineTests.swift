import Foundation
import Testing
@testable import SafetyEngine
@testable import BranchSpaceModels

@Suite("Safety engine")
struct SafetyEngineTests {
    @Test("protected paths can never become cleanup candidates")
    func protectedPathsAreRejected() throws {
        let project = URL(fileURLWithPath: "/Projects/BranchSpace")
        let policy = SafetyPolicy(projectRoot: project)
        let candidates = [
            URL(fileURLWithPath: "/Projects/BranchSpace/Sources/App.swift"),
            URL(fileURLWithPath: "/Projects/BranchSpace/.git/objects"),
            URL(fileURLWithPath: "/Projects/BranchSpace/node_modules")
        ]

        let plan = try policy.makePlan(
            project: ProjectRecord(
                id: "project-1",
                repositoryName: "BranchSpace",
                branchName: "main",
                path: project,
                packageManager: .npm,
                lastSourceActivity: Date(timeIntervalSince1970: 0),
                state: .dormant,
                totalBytes: 10_000,
                reclaimableBytes: 8_000
            ),
            discoveredPaths: candidates,
            mode: .trash
        )

        #expect(plan.candidates.count == 1)
        #expect(plan.candidates.first?.path.lastPathComponent == "node_modules")
        #expect(plan.protectedReasons.contains { $0.path.lastPathComponent == "Sources" })
        #expect(plan.protectedReasons.contains { $0.path.lastPathComponent == ".git" })
    }

    @Test("user rules extend safe generated paths but cannot override protected files")
    func customRulesStayWithinAllowlist() throws {
        let project = URL(fileURLWithPath: "/Projects/BranchSpace")
        let policy = SafetyPolicy(projectRoot: project, customGeneratedNames: [".custom-cache"])
        let plan = try policy.makePlan(
            project: ProjectRecord(
                id: "project-2",
                repositoryName: "BranchSpace",
                branchName: "feature/cache",
                path: project,
                packageManager: .bun,
                lastSourceActivity: Date(),
                state: .recent,
                totalBytes: 1_000,
                reclaimableBytes: 300
            ),
            discoveredPaths: [
                project.appendingPathComponent(".custom-cache"),
                project.appendingPathComponent(".env")
            ],
            mode: .hibernate
        )

        #expect(plan.candidates.map(\.path.lastPathComponent) == [".custom-cache"])
        #expect(plan.mode == .hibernate)
        #expect(plan.fingerprint.isEmpty == false)
    }

    @Test("wake commands disable lifecycle scripts by default")
    func wakeCommandsAreConservative() throws {
        let plan = try WakeCommandBuilder().make(
            for: .pnpm,
            workingDirectory: URL(fileURLWithPath: "/Projects/BranchSpace")
        )

        #expect(plan.executable == "pnpm")
        #expect(plan.arguments == ["install", "--frozen-lockfile", "--ignore-scripts"])
        #expect(plan.scriptsEnabled == false)
        #expect(plan.displayCommand.contains("--ignore-scripts"))
    }

    @Test("cleanup execution requires explicit confirmation")
    func cleanupRequiresConfirmation() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-safety-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 4_096).write(to: root.appendingPathComponent("node_modules/package.bin"))
        defer { try? FileManager.default.removeItem(at: root) }

        let project = ProjectRecord(
            id: "project-3",
            repositoryName: "BranchSpace",
            branchName: "main",
            path: root,
            packageManager: .npm,
            lastSourceActivity: Date(),
            state: .recent,
            totalBytes: 100,
            reclaimableBytes: 50
        )
        let plan = try SafetyPolicy(projectRoot: root).makePlan(
            project: project,
            discoveredPaths: [root.appendingPathComponent("node_modules")],
            mode: .hibernate
        )

        #expect(plan.estimatedBytes > 0)
        #expect(throws: SafetyEngineError.confirmationRequired) {
            _ = try CleanupExecutor().execute(
                plan: plan,
                project: project,
                policy: SafetyPolicy(projectRoot: root),
                confirmation: false
            )
        }
    }

    @Test("permanent hibernation requires Pro authorization")
    func permanentHibernationRequiresAuthorization() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-pro-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let project = ProjectRecord(
            id: "project-pro-authorization",
            repositoryName: "BranchSpace",
            branchName: "main",
            path: root,
            packageManager: .npm,
            lastSourceActivity: Date(),
            state: .recent,
            totalBytes: 100,
            reclaimableBytes: 50
        )
        let policy = SafetyPolicy(projectRoot: root)
        let plan = try policy.makePlan(
            project: project,
            discoveredPaths: [root.appendingPathComponent("node_modules")],
            mode: .hibernate
        )

        #expect(throws: SafetyEngineError.proAuthorizationRequired) {
            _ = try CleanupExecutor().execute(
                plan: plan,
                project: project,
                policy: policy,
                confirmation: true
            )
        }
    }

    @Test("symlink escapes remain outside the cleanup boundary")
    func symlinkEscapesAreRejected() throws {
        let fixture = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-symlink-\(UUID().uuidString)")
        let project = fixture.appendingPathComponent("project")
        let outside = fixture.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fixture) }

        try FileManager.default.createSymbolicLink(
            at: project.appendingPathComponent("node_modules"),
            withDestinationURL: outside.appendingPathComponent("node_modules")
        )

        let projectRecord = ProjectRecord(
            id: "project-symlink",
            repositoryName: "BranchSpace",
            branchName: "main",
            path: project,
            packageManager: .npm,
            lastSourceActivity: Date(),
            state: .recent,
            totalBytes: 100,
            reclaimableBytes: 50
        )
        let plan = try SafetyPolicy(projectRoot: project).makePlan(
            project: projectRecord,
            discoveredPaths: [project.appendingPathComponent("node_modules")],
            mode: .trash
        )

        #expect(plan.candidates.isEmpty)
        #expect(plan.protectedReasons.contains { $0.reason.contains("Outside") })
    }
}
