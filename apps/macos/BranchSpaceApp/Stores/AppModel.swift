import AppKit
import Foundation
import Observation
import BranchSpaceModels
import BranchSpacePersistence
import GitEngine
import ProServices
import SafetyEngine
import ScannerCore

struct CleanupReviewItem: Identifiable, Sendable {
    let project: ProjectRecord
    let plan: CleanupPlan

    var id: String { plan.id }
}

struct CleanupReview: Identifiable, Sendable {
    let items: [CleanupReviewItem]

    var id: String {
        items.map(\.id).joined(separator: ",")
    }

    var estimatedBytes: UInt64 {
        items.reduce(0) { $0 + $1.plan.estimatedBytes }
    }

    var candidateCount: Int {
        items.reduce(0) { $0 + $1.plan.candidates.count }
    }
}

@MainActor
@Observable
final class AppModel {
    var selection: NavigationItem = .overview
    var root: URL?
    var repositories: [RepositoryRecord] = []
    var projects: [ProjectRecord] = []
    var scanIssues: [ScanIssue] = []
    var receipts: [CleanupReceipt] = []
    var recommendations: [Recommendation] = []
    var selectedProjectID: String?
    var currentReview: CleanupReview?
    var isScanning = false
    var isBuildingCleanupReview = false
    var scanProgress: ScanProgress?
    var errorMessage: String?
    var statusMessage = "Select a project folder to begin."

    private var store: SQLiteStore?
    private let bookmarkStore = SecurityScopedBookmarkStore()
    private var scanTask: Task<Void, Never>?
    private var cleanupPlanTask: Task<Void, Never>?
    private var cleanupPlanRequestID = UUID()

    init() {
        root = bookmarkStore.resolve()
        let supportDirectory = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appendingPathComponent("BranchSpace", isDirectory: true)
        if let supportDirectory {
            try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
            store = try? SQLiteStore(url: supportDirectory.appendingPathComponent("history.sqlite"))
            receipts = (try? store?.receipts()) ?? []
        }
        if let root {
            statusMessage = "Ready to scan \(root.lastPathComponent)."
            Task { @MainActor [weak self] in
                self?.scan()
            }
        }
    }

    var selectedProject: ProjectRecord? {
        if let selectedProjectID { return projects.first { $0.id == selectedProjectID } }
        return projects.first
    }

    var suggestedLocations: [SuggestedLocation] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            SuggestedLocation(url: home.appendingPathComponent("Documents/GitHub", isDirectory: true), title: "GitHub", detail: "Your Git repositories live here.", systemImage: "arrow.triangle.branch"),
            SuggestedLocation(url: home.appendingPathComponent("Documents/Gitlab", isDirectory: true), title: "GitLab", detail: "Scan your GitLab projects.", systemImage: "shippingbox.fill"),
            SuggestedLocation(url: home.appendingPathComponent("Projects"), title: "Projects", detail: "A focused home for repositories.", systemImage: "folder.fill"),
            SuggestedLocation(url: home.appendingPathComponent("Developer"), title: "Developer", detail: "Common place for local development.", systemImage: "hammer.fill"),
            SuggestedLocation(url: home.appendingPathComponent("Code"), title: "Code", detail: "Scan your coding workspace.", systemImage: "chevron.left.forwardslash.chevron.right"),
            SuggestedLocation(url: home.appendingPathComponent("Workspace"), title: "Workspace", detail: "A shared space for projects.", systemImage: "rectangle.3.group.fill"),
            SuggestedLocation(url: home.appendingPathComponent("Documents"), title: "Documents", detail: "Useful if projects live here.", systemImage: "doc.text.fill")
        ]
        var seen = Set<String>()
        return candidates.filter { location in
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: location.url.path, isDirectory: &isDirectory) && isDirectory.boolValue
            guard exists else { return false }
            return seen.insert(location.url.standardizedFileURL.path).inserted
        }
    }

    var totalBytes: UInt64 { projects.reduce(0) { $0 + $1.totalBytes } }
    var reclaimableBytes: UInt64 { projects.reduce(0) { $0 + $1.reclaimableBytes } }
    var dormantCount: Int { projects.filter { $0.state == .dormant }.count }
    var visibleProjectCount: Int { max(projects.count, scanProgress?.measuredProjects ?? 0) }
    var visibleRepositoryCount: Int { max(repositories.count, scanProgress?.discoveredRepositories ?? 0) }
    var volumeStorage: VolumeStorage? { root.flatMap(VolumeStorage.read(from:)) }

    func chooseRoot(startingAt suggestedURL: URL? = nil) {
        let panel = NSOpenPanel()
        panel.title = "Choose your projects folder"
        panel.message = "BranchSpace only scans folders you explicitly choose."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = suggestedURL ?? root
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.selectRoot(url)
        }
    }

    func selectRoot(_ url: URL) {
        do {
            try bookmarkStore.save(root: url)
        } catch {
            errorMessage = "BranchSpace could not save access to this folder. Choose it again from the folder picker and try once more."
            return
        }
        root = url
        selection = .overview
        scan()
    }

    func scan() {
        guard let root else { return }
        scanTask?.cancel()
        isScanning = true
        errorMessage = nil
        scanIssues = []
        scanProgress = ScanProgress(
            phase: .discovering,
            discoveredRepositories: 0,
            totalRepositories: 0,
            measuredProjects: 0,
            totalProjects: 0,
            currentLocation: root
        )
        statusMessage = "Scanning \(root.lastPathComponent)…"
        let hasSecurityScope = root.startAccessingSecurityScopedResource()
        let progressStore = ScanProgressStore()
        scanTask = Task { @MainActor [weak self] in
            let monitor = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    if let progress = await progressStore.latest() {
                        self?.scanProgress = progress
                        if !progress.repositories.isEmpty {
                            self?.repositories = progress.repositories
                        }
                        if let latestProject = progress.latestProject {
                            if let index = self?.projects.firstIndex(where: { $0.id == latestProject.id }) {
                                self?.projects[index] = latestProject
                            } else {
                                self?.projects.append(latestProject)
                            }
                        }
                        self?.statusMessage = self?.statusMessage(for: progress) ?? "Scanning locally…"
                    }
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
            }
            defer {
                monitor.cancel()
                if hasSecurityScope { root.stopAccessingSecurityScopedResource() }
                self?.isScanning = false
            }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try ProjectScanner().scan(root: root) { progress in
                        Task { await progressStore.record(progress) }
                    }
                }.value
                self?.repositories = result.repositories
                self?.projects = result.projects
                self?.scanIssues = result.issues
                let context = self?.recommendationContext(for: result) ?? RecommendationContext()
                self?.recommendations = RecommendationEngine().recommend(for: result.projects, context: context)
                try? self?.store?.save(scan: ScanSnapshot(
                    root: result.root,
                    scannedAt: result.scannedAt,
                    projectCount: result.projects.count,
                    repositoryCount: result.repositories.count
                ))
                self?.selectedProjectID = result.projects.first?.id
                if result.projects.isEmpty {
                    self?.statusMessage = result.issues.isEmpty
                        ? "No projects found in \(root.lastPathComponent). Choose a focused repository folder to scan."
                        : "No readable projects found. \(result.issues.count) path\(result.issues.count == 1 ? " needs" : "s need") attention."
                } else if result.issues.isEmpty {
                    self?.statusMessage = "Scanned \(result.projects.count) project\(result.projects.count == 1 ? "" : "s")."
                } else {
                    self?.statusMessage = "Scanned \(result.projects.count) projects. \(result.issues.count) path\(result.issues.count == 1 ? " needs" : "s need") attention."
                }
            } catch {
                self?.errorMessage = error.localizedDescription
                self?.statusMessage = "Scan needs attention."
            }
        }
    }

    private func statusMessage(for progress: ScanProgress) -> String {
        switch progress.phase {
        case .discovering:
            return "Looking for Git repositories in \(root?.lastPathComponent ?? "selected folder")…"
        case .measuring:
            if progress.totalRepositories == 0 {
                return "Checking for project folders…"
            }
            if progress.measuredProjects == 0 {
                return "Found \(progress.discoveredRepositories) repositories. Measuring storage…"
            }
            let issueSuffix = progress.issueCount == 0 ? "" : " · \(progress.issueCount) skipped"
            return "Found \(progress.discoveredRepositories) repositories · Measuring \(progress.measuredProjects) of \(progress.totalProjects)\(issueSuffix)…"
        case .completed:
            return statusMessage
        }
    }

    func buildPlan(for project: ProjectRecord, mode: CleanupMode = .trash) {
        buildPlans(for: [project], mode: mode)
    }

    func buildPlans(for projects: [ProjectRecord], mode: CleanupMode = .trash) {
        let uniqueProjects = projects.reduce(into: [String: ProjectRecord]()) { result, project in
            result[project.id] = project
        }.values.sorted { $0.repositoryName.localizedCaseInsensitiveCompare($1.repositoryName) == .orderedAscending }

        cleanupPlanTask?.cancel()
        let requestID = UUID()
        cleanupPlanRequestID = requestID
        isBuildingCleanupReview = true
        errorMessage = nil
        statusMessage = uniqueProjects.count == 1
            ? "Preparing a safe cleanup review…"
            : "Preparing a safe review for \(uniqueProjects.count) worktrees…"

        cleanupPlanTask = Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                CleanupPlanBuildResult.make(for: uniqueProjects, mode: mode)
            }.value

            guard let self, !Task.isCancelled, self.cleanupPlanRequestID == requestID else { return }
            self.isBuildingCleanupReview = false

            if !result.failures.isEmpty {
                self.errorMessage = result.failures.joined(separator: " ")
            }

            guard !result.reviewItems.isEmpty else {
                if !result.blockedProjects.isEmpty {
                    self.errorMessage = "These projects appear to be in use: \(result.blockedProjects.joined(separator: ", ")). Close their development servers or terminals and try again."
                }
                self.statusMessage = "No cleanup review could be prepared."
                return
            }

            self.currentReview = CleanupReview(items: result.reviewItems)
            if !result.blockedProjects.isEmpty {
                self.errorMessage = "Skipped active projects: \(result.blockedProjects.joined(separator: ", ")). The remaining projects are ready for review."
            }
            self.statusMessage = result.reviewItems.count == 1 && result.reviewItems[0].plan.candidates.isEmpty
                ? "No safe generated data found."
                : "Review the proposed cleanup before continuing."
        }
    }

    private func recommendationContext(for result: ScanResult) -> RecommendationContext {
        var agentWorkspaceProjectIDs = Set<String>()
        var mergedBranchProjectIDs = Set<String>()

        for project in result.projects where !AgentDetector().detect(in: project.path).isEmpty {
            agentWorkspaceProjectIDs.insert(project.id)
        }

        for repository in result.repositories {
            guard let mergedBranches = try? GitRepositoryDiscoverer().mergedBranchNames(at: repository.root) else { continue }
            for project in result.projects where project.repositoryName == repository.repositoryName && mergedBranches.contains(project.branchName) {
                mergedBranchProjectIDs.insert(project.id)
            }
        }

        return RecommendationContext(
            agentWorkspaceProjectIDs: agentWorkspaceProjectIDs,
            mergedBranchProjectIDs: mergedBranchProjectIDs
        )
    }

    func executeCurrentReview() {
        guard let currentReview else { return }

        var completedReceipts: [CleanupReceipt] = []
        var failedItems: [CleanupReviewItem] = []

        for item in currentReview.items {
            do {
                let policy = SafetyPolicy(projectRoot: item.project.path)
                let receipt = try CleanupExecutor().execute(
                    plan: item.plan,
                    project: item.project,
                    policy: policy,
                    confirmation: true
                )
                try store?.save(receipt: receipt)
                try store?.save(manifest: CleanupManifest(
                    receiptID: receipt.id,
                    projectID: receipt.projectID,
                    createdAt: receipt.createdAt,
                    paths: receipt.paths
                ))
                completedReceipts.append(receipt)
            } catch {
                failedItems.append(item)
            }
        }

        receipts = (try? store?.receipts()) ?? receipts

        if failedItems.isEmpty {
            let hasAttention = completedReceipts.contains { $0.status != .completed }
            statusMessage = hasAttention
                ? "Cleanup finished with items needing attention."
                : "Cleanup recorded in History."
            self.currentReview = nil
            scan()
        } else {
            self.currentReview = CleanupReview(items: failedItems)
            let names = failedItems.map { $0.project.repositoryName + " / " + $0.project.branchName }
            errorMessage = "Some cleanups need attention: \(names.joined(separator: ", ")). Nothing else will be attempted until you review the remaining plan."
        }
    }

    func copyWakeCommand(for receipt: CleanupReceipt) {
        guard let command = receipt.wakeCommand else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        statusMessage = "Wake command copied."
    }

    func openProject(_ project: ProjectRecord) {
        NSWorkspace.shared.open(project.path)
    }

    func openTerminal(_ project: ProjectRecord) {
        let escapedPath = project.path.path.replacingOccurrences(of: "'", with: "'\\''")
        let script = "tell application \"Terminal\" to do script \"cd '\(escapedPath)'\""
        NSAppleScript(source: script)?.executeAndReturnError(nil)
    }
}

private struct CleanupPlanBuildResult: Sendable {
    let reviewItems: [CleanupReviewItem]
    let blockedProjects: [String]
    let failures: [String]

    static func make(for projects: [ProjectRecord], mode: CleanupMode) -> Self {
        var reviewItems: [CleanupReviewItem] = []
        var blockedProjects: [String] = []
        var failures: [String] = []

        for project in projects {
            if Task.isCancelled { break }
            if ActiveProcessDetector().isLocked(projectRoot: project.path) {
                blockedProjects.append(project.repositoryName + " / " + project.branchName)
                continue
            }

            do {
                let plan = try SafetyPolicy(projectRoot: project.path).makePlan(
                    project: project,
                    discoveredPaths: project.generatedPaths,
                    mode: mode
                )
                reviewItems.append(CleanupReviewItem(project: project, plan: plan))
            } catch {
                failures.append("Could not prepare \(project.repositoryName) / \(project.branchName): \(error.localizedDescription)")
            }
        }

        return Self(reviewItems: reviewItems, blockedProjects: blockedProjects, failures: failures)
    }
}

private actor ScanProgressStore {
    private var progress: ScanProgress?

    func record(_ progress: ScanProgress) {
        self.progress = progress
    }

    func latest() -> ScanProgress? {
        progress
    }
}
