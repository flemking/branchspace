import Foundation
import Observation
import BranchSpaceModels
import SafetyEngine
import DeveloperData

/// One Wake: reinstalling a worktree's dependencies from its lockfile, with the package manager's output streaming
/// into view. Scripts stay disabled (`--ignore-scripts`), the same command the receipt and inspector show. Settings
/// that still run project code (`codeHooks`) are shown before the person confirms.
@MainActor
@Observable
final class WakeSession: Identifiable {
    enum State: Equatable {
        case ready
        case running
        case succeeded
        case failed(String)
        case cancelled
    }

    let id = UUID()
    let projectName: String
    let plan: WakePlan
    /// Project settings that make the install run a program the project names (`--ignore-scripts` doesn't stop them).
    let codeHooks: [String]
    private(set) var state: State = .ready
    private(set) var log = ""
    private var process: Process?
    private static let logLimit = 200_000

    init(projectName: String, plan: WakePlan, codeHooks: [String] = []) {
        self.projectName = projectName
        self.plan = plan
        self.codeHooks = codeHooks
    }

    /// A session for `project`, or nil when it has no lockfile to wake from.
    convenience init?(project: ProjectRecord) {
        guard let plan = try? WakeCommandBuilder().make(for: project.packageManager, workingDirectory: project.path) else { return nil }
        self.init(projectName: project.branchName.isEmpty ? project.repositoryName : project.branchName, plan: plan,
                  codeHooks: WakeCommandBuilder.projectCodeHooks(in: project.path))
    }

    var isRunning: Bool { state == .running }

    func start() {
        guard state != .running else { return }
        log = ""
        state = .running
        Task { @MainActor [weak self] in
            guard let self else { return }
            let path = await ShellEnvironment.path()
            self.launch(path: path)
        }
    }

    func cancel() {
        guard state == .running else { return }
        process?.terminate()
        state = .cancelled
    }

    private func launch(path: String) {
        guard state == .running else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [plan.executable] + plan.arguments
        process.currentDirectoryURL = plan.workingDirectory
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = path
        environment["CI"] = "1"          // no interactive prompts or spinners
        environment["NO_COLOR"] = "1"
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in self?.append(text) }
        }
        process.terminationHandler = { [weak self] finished in
            pipe.fileHandleForReading.readabilityHandler = nil
            let status = finished.terminationStatus
            let reason = finished.terminationReason
            Task { @MainActor in self?.finish(status: status, reason: reason) }
        }
        append("$ \(plan.displayCommand)\n")
        do {
            try process.run()
            self.process = process
        } catch {
            state = .failed("\(plan.executable) couldn't be started. Is it installed? \(error.localizedDescription)")
        }
    }

    private func append(_ text: String) {
        log += text
        if log.count > Self.logLimit { log = String(log.suffix(Self.logLimit)) }
    }

    private func finish(status: Int32, reason: Process.TerminationReason) {
        process = nil
        guard state == .running else { return }
        if status == 0 {
            state = .succeeded
        } else if status == 127 {
            state = .failed("\(plan.executable) isn't installed, or isn't on your shell's PATH.")
        } else {
            state = .failed("\(plan.executable) stopped with exit code \(status). The log above says why.")
        }
    }
}
