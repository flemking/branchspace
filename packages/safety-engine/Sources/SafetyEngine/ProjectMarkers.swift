import Foundation

/// The files that say "a project lives in this folder". Used to find sub-projects inside a repository (a Tauri app's
/// `src-tauri`, a monorepo's `frontend`) and to decide whether a folder like `target` is generated.
public enum ProjectMarkers {
    /// Lowercased names of project files. `.git` is not one: a folder holding one is a repository of its own.
    public static let files: Set<String> = [
        "package.json", "package-lock.json", "pnpm-lock.yaml", "yarn.lock", "bun.lock", "bun.lockb",
        "cargo.toml", "pyproject.toml", "requirements.txt", "uv.lock", "package.swift", "build.gradle",
        "build.gradle.kts", "pom.xml", "podfile", "composer.json", "mix.exs"
    ]

    /// True when `directory` holds at least one project file.
    public static func isProjectFolder(_ directory: URL) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.contains { files.contains($0.lowercased()) }
    }
}

/// Finds the folders inside a project that hold projects of their own, so their generated folders (`src-tauri/target`,
/// `frontend/node_modules`) can be found too. Bounded: three levels deep, a few hundred folders, never through a symbolic
/// link, a repository of its own, or a generated folder.
public struct SubprojectFinder: Sendable {
    public static let maximumDepth = ProjectBoundary.maximumNesting
    public static let maximumFolders = 500

    public init() {}

    /// The sub-project folders below `root` (not `root` itself), sorted by path.
    public func find(in root: URL, isCancelled: @Sendable () -> Bool = { false }) -> [URL] {
        let root = root.standardizedFileURL
        var found: [URL] = []
        var queue: [(url: URL, depth: Int)] = [(root, 0)]
        var visited = 0
        var next = 0
        while next < queue.count, visited < Self.maximumFolders {
            if isCancelled() { break }
            let (folder, depth) = queue[next]
            next += 1
            visited += 1
            guard depth < Self.maximumDepth,
                  let children = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [])
            else { continue }
            for child in children.sorted(by: { $0.path < $1.path }) {
                let name = child.lastPathComponent.lowercased()
                guard !ProjectBoundary.neverDescendNames.contains(name), EntryType(of: child) == .directory else { continue }
                // A folder with its own `.git` is another repository or a worktree, judged on its own.
                if FileManager.default.fileExists(atPath: child.appendingPathComponent(".git").path) { continue }
                if ProjectMarkers.isProjectFolder(child) { found.append(child.standardizedFileURL) }
                queue.append((child, depth + 1))
            }
        }
        return found.sorted { $0.path < $1.path }
    }
}
