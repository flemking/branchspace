import Foundation
import Observation
import BranchSpaceModels
import SafetyEngine

/// One Wake: reinstalling a worktree's dependencies from its lockfile, with the package manager's output streaming
/// into view. Scripts stay disabled (`--ignore-scripts`), the same command the receipt and inspector show.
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
    private(set) var state: State = .ready
    private(set) var log = ""
    private var process: Process?
    private static let logLimit = 200_000

    init(projectName: String, plan: WakePlan) {
        self.projectName = projectName
        self.plan = plan
    }

    /// A session for `project`, or nil when it has no lockfile to wake from.
    convenience init?(project: ProjectRecord) {
        guard let plan = try? WakeCommandBuilder().make(for: project.packageManager, workingDirectory: project.path) else { return nil }
        self.init(projectName: project.branchName.isEmpty ? project.repositoryName : project.branchName, plan: plan)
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

/// The PATH the user's login shell sets up. Apps opened from Finder get a minimal PATH that misses Homebrew, nvm,
/// Volta or Bun, so package managers wouldn't be found without it.
enum ShellEnvironment {
    private static let fallback = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

    static func path() async -> String {
        await Task.detached(priority: .userInitiated) { resolve() }.value
    }

    nonisolated static func resolve() -> String {
        let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        // Interactive login, so .zshrc-style setups (nvm) apply too; markers keep banners out of the result.
        process.arguments = ["-ilc", "printf '__BS_PATH__%s__BS_PATH__' \"$PATH\""]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return withExtras(fallback) }
        let deadline = Date().addingTimeInterval(5)
        while process.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        if process.isRunning { process.terminate(); return withExtras(fallback) }
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return withExtras(parse(output) ?? fallback)
    }

    nonisolated static func parse(_ output: String) -> String? {
        let parts = output.components(separatedBy: "__BS_PATH__")
        guard parts.count >= 3, !parts[1].isEmpty else { return nil }
        return parts[1]
    }

    /// Adds the usual per-user tool folders that a shell setup might not export.
    nonisolated static func withExtras(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extras = ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.bun/bin", "\(home)/.volta/bin", "\(home)/Library/pnpm"]
        var entries = path.split(separator: ":").map(String.init)
        for extra in extras where !entries.contains(extra) { entries.append(extra) }
        return entries.joined(separator: ":")
    }
}
