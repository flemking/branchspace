import Foundation
import BranchSpaceModels
import BranchSpacePersistence
import SafetyEngine
import ScannerCore

@main
struct BranchSpaceCLI {
    static func main() {
        do {
            try run(arguments: Array(CommandLine.arguments.dropFirst()))
        } catch {
            FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private static func run(arguments: [String]) throws {
        guard let command = arguments.first else {
            printUsage()
            return
        }
        switch command {
        case "scan", "analyze":
            let result = try ProjectScanner().scan(root: path(arguments.dropFirst())) { progress in
                let location = progress.currentLocation?.lastPathComponent ?? "selected folder"
                let line = "progress: \(progress.phase.rawValue) · \(progress.discoveredRepositories) repositories · \(progress.measuredProjects)/\(progress.totalProjects) projects · \(location)\n"
                FileHandle.standardError.write(Data(line.utf8))
            }
            let store = try historyStore()
            try store.save(scan: ScanSnapshot(
                root: result.root,
                scannedAt: result.scannedAt,
                projectCount: result.projects.count,
                repositoryCount: result.repositories.count
            ))
            try printJSON(result)
        case "plan":
            let root = try path(arguments.dropFirst())
            let mode = arguments.contains("--hibernate") ? CleanupMode.hibernate : .trash
            let result = try ProjectScanner().scan(root: root)
            let plans = try result.projects.map { project in
                try SafetyPolicy(projectRoot: project.path).makePlan(project: project, discoveredPaths: project.generatedPaths, mode: mode)
            }
            try printJSON(plans)
        case "apply":
            let root = try path(arguments.dropFirst())
            let mode = arguments.contains("--hibernate") ? CleanupMode.hibernate : .trash
            guard arguments.contains("--confirm") else { throw CLIError.confirmationRequired }
            let result = try ProjectScanner().scan(root: root)
            let store = try historyStore()
            for project in result.projects {
                let plan = try SafetyPolicy(projectRoot: project.path).makePlan(project: project, discoveredPaths: project.generatedPaths, mode: mode)
                let receipt = try CleanupExecutor().execute(plan: plan, project: project, policy: SafetyPolicy(projectRoot: project.path), confirmation: true)
                try store.save(receipt: receipt)
                try store.save(manifest: CleanupManifest(
                    receiptID: receipt.id,
                    projectID: receipt.projectID,
                    createdAt: receipt.createdAt,
                    paths: receipt.paths
                ))
                try printJSON(receipt)
            }
        case "wake":
            let root = try path(arguments.dropFirst())
            let result = try ProjectScanner().scan(root: root)
            let scriptsEnabled = arguments.contains("--allow-scripts")
            let plans = try result.projects.map { project in
                try WakeCommandBuilder().make(for: project.packageManager, workingDirectory: project.path, scriptsEnabled: scriptsEnabled)
            }
            try printJSON(plans)
        case "help", "--help", "-h":
            printUsage()
        default:
            throw CLIError.unknownCommand(command)
        }
    }

    private static func path<S: Sequence>(_ arguments: S) throws -> URL where S.Element == String {
        guard let value = arguments.first(where: { _ in true }) else { throw CLIError.pathRequired }
        return URL(fileURLWithPath: value).standardizedFileURL
    }

    private static func printJSON<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        print(String(data: try encoder.encode(value), encoding: .utf8) ?? "{}")
    }

    private static func historyStore() throws -> SQLiteStore {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("BranchSpace", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try SQLiteStore(url: directory.appendingPathComponent("history.sqlite"))
    }

    private static func printUsage() {
        print("""
        BranchSpace CLI

        Usage:
          branchspace scan <folder>
          branchspace analyze <folder>
          branchspace plan <folder> [--hibernate]
          branchspace apply <folder> [--hibernate] --confirm
          branchspace wake <folder> [--allow-scripts]
        """)
    }
}

private enum CLIError: Error, LocalizedError {
    case pathRequired
    case confirmationRequired
    case unknownCommand(String)

    var errorDescription: String? {
        switch self {
        case .pathRequired: return "A folder path is required."
        case .confirmationRequired: return "apply requires --confirm because it changes files."
        case .unknownCommand(let command): return "Unknown command: \(command). Run branchspace help."
        }
    }
}
