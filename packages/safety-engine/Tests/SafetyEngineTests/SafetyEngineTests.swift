import Foundation
import Testing
@testable import SafetyEngine
@testable import BranchSpaceModels

@Suite("Safety engine")
struct SafetyEngineTests {
    @Test("protected paths can never become cleanup candidates")
    func protectedPathsAreRejected() throws {
        let fixture = try TemporaryProject(directories: ["Sources", ".git/objects", "node_modules"])
        defer { fixture.remove() }
        let project = fixture.root
        let policy = SafetyPolicy(projectRoot: project)
        let candidates = [
            project.appendingPathComponent("Sources/App.swift"),
            project.appendingPathComponent(".git/objects"),
            project.appendingPathComponent("node_modules")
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
                reclaimableBytes: 8_000,
                generatedItems: [eligible("node_modules", .dependencies)]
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
        // Custom names are Tier B: in a Git working tree they are eligible only when the ignore rules exclude them.
        let fixture = try TemporaryProject(directories: [".custom-cache", ".other-cache", ".env.local"], files: [".env"])
        defer { fixture.remove() }
        let project = fixture.root
        let customNames: Set<String> = [".custom-cache", ".other-cache", ".env.local", ".env"]
        let items = try GeneratedDataClassifier(
            projectRoot: project,
            customGeneratedNames: customNames,
            gitProvider: StubGitTracking(ignored: [".custom-cache", ".env.local"])
        ).classifyProject()
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.relativePath, $0) })
        #expect(byName[".custom-cache"]?.isEligible == true)
        #expect(byName[".other-cache"]?.exclusion?.code == .notIgnoredByGit)
        #expect(byName[".env.local"]?.exclusion == GeneratedItemExclusion(code: .protectedName, message: "Environment files are never modified."))
        #expect(byName[".env"]?.isEligible == false)

        let policy = SafetyPolicy(projectRoot: project, customGeneratedNames: customNames)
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
                reclaimableBytes: 300,
                generatedItems: items
            ),
            discoveredPaths: [
                project.appendingPathComponent(".custom-cache"),
                project.appendingPathComponent(".other-cache"),
                project.appendingPathComponent(".env.local"),
                project.appendingPathComponent(".env")
            ],
            mode: .hibernate
        )

        #expect(plan.candidates.map(\.path.lastPathComponent) == [".custom-cache"])
        #expect(plan.protectedReasons.contains { $0.path.lastPathComponent == ".env" && $0.reason == "Environment files are never modified." })
        #expect(plan.protectedReasons.contains { $0.path.lastPathComponent == ".env.local" })
        #expect(plan.protectedReasons.contains { $0.path.lastPathComponent == ".other-cache" })
        #expect(plan.mode == .hibernate)
        #expect(plan.fingerprint.isEmpty == false)
    }

    @Test("a plan includes eligible items only and explains every excluded one")
    func planExplainsExcludedItems() throws {
        let fixture = try TemporaryProject(directories: ["node_modules", "dist", "build"], files: ["out"])
        defer { fixture.remove() }
        let project = fixture.root
        let items = try GeneratedDataClassifier(
            projectRoot: project,
            gitProvider: StubGitTracking(tracked: ["build": 3])
        ).classifyProject()
        let record = ProjectRecord(
            id: "project-plan",
            repositoryName: "BranchSpace",
            branchName: "main",
            path: project,
            packageManager: .npm,
            lastSourceActivity: Date(),
            state: .dormant,
            totalBytes: 100,
            reclaimableBytes: 50,
            generatedItems: items
        )

        // Every discovered path is offered, including excluded ones, to prove the plan re-checks them.
        let plan = try SafetyPolicy(projectRoot: project).makePlan(
            project: record,
            discoveredPaths: ["node_modules", "dist", "build", "out"].map(project.appendingPathComponent),
            mode: .trash
        )

        #expect(plan.candidates.map(\.path.lastPathComponent) == ["node_modules"])
        func reason(_ name: String) -> String? {
            plan.protectedReasons.first { $0.path.lastPathComponent == name }?.reason
        }
        #expect(reason("dist") == "Not listed in .gitignore — it may contain source files.")
        #expect(reason("build") == "Contains 3 files tracked by Git.")
        #expect(reason("out") == "Is a file, not a folder — only generated folders are cleaned.")
        #expect(reason("node_modules") == nil)
        #expect(Set(plan.protectedReasons.map(\.id)).count == plan.protectedReasons.count)
    }

    @Test("a plan never trusts a generated folder a scan didn't verify")
    func unverifiedFoldersAreNotCandidates() throws {
        let fixture = try TemporaryProject(directories: ["node_modules"])
        defer { fixture.remove() }
        let project = fixture.root
        let record = ProjectRecord(
            id: "project-unverified",
            repositoryName: "BranchSpace",
            branchName: "main",
            path: project,
            packageManager: .npm,
            lastSourceActivity: Date(),
            state: .dormant,
            totalBytes: 100,
            reclaimableBytes: 50
        )

        let plan = try SafetyPolicy(projectRoot: project).makePlan(
            project: record,
            discoveredPaths: [project.appendingPathComponent("node_modules")],
            mode: .trash
        )

        #expect(plan.candidates.isEmpty)
        #expect(plan.protectedReasons.map(\.path.lastPathComponent) == ["node_modules"])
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
            reclaimableBytes: 50,
            generatedItems: [eligible("node_modules", .dependencies)]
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

    private func eligible(_ name: String, _ kind: GeneratedItemKind) -> GeneratedItem {
        GeneratedItem(relativePath: name, kind: kind, bytes: 4_096, isDirectory: true, exclusion: nil)
    }
}
