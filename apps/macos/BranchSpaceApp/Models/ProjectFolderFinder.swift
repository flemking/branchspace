import Foundation

/// Finds where someone keeps their projects, so the first scan needs no folder picker.
///
/// Only common folders directly in the home folder are looked at (`~/Developer`, `~/Projects`…), never Documents,
/// Desktop or Downloads, so no macOS permission prompt appears. A folder counts when projects are inside it; the one
/// with the most comes first (Free scans that one).
enum ProjectFolderFinder {
    static let candidateNames = [
        "Developer", "Projects", "projects", "Code", "code", "Workspace", "workspace", "src", "repos", "GitHub",
        "github", "git", "dev", "Dev", "work", "Work", "Sites"
    ]

    /// Files that mark a folder as a project.
    static let markers = [
        ".git", "package.json", "Cargo.toml", "Package.swift", "pyproject.toml", "go.mod", "Gemfile", "pom.xml",
        "build.gradle", "build.gradle.kts", "composer.json", "pubspec.yaml", "deno.json", "mix.exs"
    ]

    static func find(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        var seen = Set<String>()
        var found: [(url: URL, projects: Int)] = []
        for name in candidateNames {
            let url = home.appendingPathComponent(name, isDirectory: true)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            // "Code" and "code" are the same folder on a case-insensitive disk.
            let key = url.resolvingSymlinksInPath().standardizedFileURL.path.lowercased()
            guard seen.insert(key).inserted else { continue }
            let count = projectCount(in: url, depth: 2)
            if count > 0 { found.append((url: url, projects: count)) }
        }
        return found.sorted { $0.projects > $1.projects }.map { $0.url }
    }

    /// Projects in `folder`, looking `depth` levels down (a folder that is a project counts once).
    static func projectCount(in folder: URL, depth: Int) -> Int {
        let manager = FileManager.default
        if markers.contains(where: { manager.fileExists(atPath: folder.appendingPathComponent($0).path) }) { return 1 }
        guard depth > 0,
              let entries = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
        else { return 0 }
        var count = 0
        for entry in entries.prefix(500) {
            guard let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isDirectory == true, values.isSymbolicLink != true else { continue }
            count += projectCount(in: entry, depth: depth - 1)
        }
        return count
    }
}
