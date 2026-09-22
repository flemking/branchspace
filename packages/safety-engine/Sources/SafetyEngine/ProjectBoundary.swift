import Foundation

/// The project-root boundary and the names that are never cleaned, shared by `SafetyPolicy` and
/// `GeneratedDataClassifier` so both judge paths identically.
struct ProjectBoundary: Sendable {
    /// The project root with symlinks resolved.
    let root: URL

    init(projectRoot: URL) {
        root = projectRoot.resolvingSymlinksInPath().standardizedFileURL
    }

    static let outsideReason = "Outside the selected project boundary."

    /// True when `url` lies strictly inside the project root.
    func contains(_ url: URL) -> Bool {
        let rootComponents = root.pathComponents
        let pathComponents = url.pathComponents
        return pathComponents.count > rootComponents.count
            && Array(pathComponents.prefix(rootComponents.count)) == rootComponents
    }

    /// True when `url` is an entry directly inside the project root.
    func isTopLevelEntry(_ url: URL) -> Bool {
        contains(url) && url.pathComponents.count == root.pathComponents.count + 1
    }

    func isProtected(_ url: URL) -> Bool {
        let components = url.pathComponents.map { $0.lowercased() }
        let name = url.lastPathComponent.lowercased()
        if components.contains(".git") { return true }
        if name == ".env" || name.hasPrefix(".env.") { return true }
        if name.hasSuffix(".lock") || name == "package-lock.json" || name == "pnpm-lock.yaml" || name == "yarn.lock" || name.hasPrefix("bun.lock") { return true }
        if name == "project.yml" || name == "project.pbxproj" || name == "branchspace.json" { return true }
        return false
    }

    func protectionReason(for url: URL) -> String {
        let components = url.pathComponents.map { $0.lowercased() }
        let name = url.lastPathComponent.lowercased()
        if components.contains(".git") { return "Git history and worktree metadata are never modified." }
        if name == ".env" || name.hasPrefix(".env.") { return "Environment files are never modified." }
        if name.hasSuffix(".lock") || name == "package-lock.json" || name == "pnpm-lock.yaml" || name == "yarn.lock" || name.hasPrefix("bun.lock") { return "Lockfiles are required to restore dependencies." }
        return "Source code and project configuration are never modified."
    }

    /// The top-level entry of the project that contains `url`, where a protection reason is reported.
    func topLevelEntry(containing url: URL) -> URL {
        let relative = url.pathComponents.dropFirst(root.pathComponents.count)
        guard let first = relative.first else { return root }
        return root.appendingPathComponent(first)
    }
}

/// What `lstat` says an entry is, without following a symbolic link.
enum EntryType: Sendable {
    case directory
    case symbolicLink
    case other
    /// The entry does not exist (or can't be examined), so it can't be judged at all.
    case missing

    init(of url: URL) {
        var status = stat()
        guard lstat(url.path, &status) == 0 else {
            self = .missing
            return
        }
        switch status.st_mode & S_IFMT {
        case S_IFDIR: self = .directory
        case S_IFLNK: self = .symbolicLink
        default: self = .other
        }
    }
}
