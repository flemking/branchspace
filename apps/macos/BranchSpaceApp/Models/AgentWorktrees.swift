import Foundation
import BranchSpaceModels

/// Where AI coding agents keep the worktrees they create outside your projects folders. BranchSpace Pro scans the ones
/// that exist automatically, so agent worktrees show up without anyone having to find these hidden folders.
enum AgentWorktrees {
    struct Location: Equatable, Sendable {
        let agent: String
        /// Relative to the home folder.
        let path: String
    }

    /// Folders agents are known to create worktrees in. Worktrees agents put inside a repository (Claude Code's
    /// `.claude/worktrees`) are already found by scanning the folder that holds the repository.
    static let known: [Location] = [
        Location(agent: "Codex", path: ".codex/worktrees"),
        Location(agent: "Cursor", path: ".cursor/worktrees"),
        Location(agent: "Windsurf", path: ".windsurf/worktrees"),
        Location(agent: "Conductor", path: "conductor/workspaces"),
        // Superpowers (Claude Code) keeps one worktree per branch in <project>/<branch>.
        Location(agent: "Superpowers", path: ".config/superpowers/worktrees"),
        // The Codex app's task folders: <date>/<task>/{work,worktrees,outputs}, repositories and worktrees inside.
        Location(agent: "Codex tasks", path: "Documents/Codex")
    ]

    /// The known agent folders that exist in `home`, as folder URLs. Folders inside ~/Documents are only looked at when
    /// `documentsAllowed` (a scanned location is already there): checking them would otherwise ask for macOS's
    /// Documents permission out of nowhere.
    static func existing(in home: URL = FileManager.default.homeDirectoryForCurrentUser, documentsAllowed: Bool = false) -> [URL] {
        known.compactMap { location in
            guard documentsAllowed || !location.path.hasPrefix("Documents/") else { return nil }
            let url = home.appendingPathComponent(location.path, isDirectory: true)
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue ? url : nil
        }
    }

    /// The agent whose folder is `url` or contains it.
    static func agent(for url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Location? {
        let path = url.standardizedFileURL.path
        return known.first { location in
            let root = home.appendingPathComponent(location.path).standardizedFileURL.path
            return path == root || path.hasPrefix(root + "/")
        }
    }

    /// What to call a location in the sidebar: "Codex" rather than the folder's own name, "worktrees",
    /// and "Your Mac" rather than the home folder's.
    static func displayName(for location: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String {
        if location.standardizedFileURL.path == home.standardizedFileURL.path { return "Your Mac" }
        guard let agent = agent(for: location, home: home),
              location.standardizedFileURL.path == home.appendingPathComponent(agent.path).standardizedFileURL.path
        else { return location.lastPathComponent }
        return agent.agent
    }

    /// The branch to show for a project. Agents often check out a commit rather than a branch (a detached HEAD), and
    /// "HEAD" says nothing; say which agent run it is instead, like "Codex · 6362".
    static func branchLabel(for project: ProjectRecord, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String {
        guard project.branchName == "HEAD" else { return project.branchName }
        guard let agent = agent(for: project.path, home: home) else { return "Detached HEAD" }
        let root = home.appendingPathComponent(agent.path).standardizedFileURL.pathComponents
        let components = project.path.standardizedFileURL.pathComponents
        // ~/.codex/worktrees/<run>/<repository>: the run folder identifies the agent task.
        let run = components.count > root.count ? components[root.count] : project.path.lastPathComponent
        return "\(agent.agent) · \(run)"
    }
}
