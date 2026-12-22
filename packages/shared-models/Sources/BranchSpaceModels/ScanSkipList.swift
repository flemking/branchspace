import Foundation

/// System and personal folders a scan never descends into: `~/Library`, `~/.Trash`, `/System`, `/Library`,
/// `/private`, `/usr`, `/bin`, `/sbin` and `/Volumes`.
///
/// A location is only skipped when the scan root isn't itself that folder or inside it, so choosing
/// `~/Library/Developer/Projects` or a folder on an external volume still works. The decision is purely about
/// paths: a folder named `Library` anywhere else is an ordinary folder.
///
/// When the scan covers the home folder, its hidden folders are skipped too, except where coding agents keep worktrees.
/// They belong to tools, and several are Git repositories that ignore what they install: `~/.nvm` ignores its Node
/// versions, so a project scan would call them rebuildable.
public struct ScanSkipList: Sendable {
    private let skippedPaths: Set<String>
    /// The home folder's components when the scan covers it, or nil.
    private let coveredHome: [String]?

    /// Hidden folders in the home folder that hold agents' worktrees, relative to it.
    public static let agentWorktreeFolders = [".codex/worktrees", ".cursor/worktrees", ".windsurf/worktrees", ".config/superpowers/worktrees"]

    public init(scanRoot: URL, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let candidates = [
            homeDirectory.appendingPathComponent("Library", isDirectory: true),
            homeDirectory.appendingPathComponent(".Trash", isDirectory: true)
        ] + ["/System", "/Library", "/private", "/usr", "/bin", "/sbin", "/Volumes"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
        let rootComponents = Self.components(of: scanRoot)
        let home = Self.components(of: homeDirectory)
        coveredHome = home.starts(with: rootComponents) ? home : nil
        skippedPaths = Set(candidates.compactMap { candidate in
            let components = Self.components(of: candidate)
            let rootIsInside = rootComponents.count >= components.count
                && Array(rootComponents.prefix(components.count)) == components
            return rootIsInside ? nil : Self.key(components)
        })
    }

    /// True when `url` is one of the skipped folders (its contents are then never walked).
    public func shouldSkip(_ url: URL) -> Bool {
        let components = Self.components(of: url)
        return skippedPaths.contains(Self.key(components)) || isToolFolder(components)
    }

    /// True for the home folder itself when the scan covers it. A dotfiles repository there isn't a project: it holds
    /// everything else, and usually ignores all of it.
    public func isHome(_ url: URL) -> Bool {
        coveredHome.map { $0 == Self.components(of: url) } ?? false
    }

    private func isToolFolder(_ components: [String]) -> Bool {
        guard let coveredHome, components.count > coveredHome.count, components.starts(with: coveredHome) else { return false }
        let relative = components.dropFirst(coveredHome.count)
        guard relative.first?.hasPrefix(".") == true else { return false }
        return !Self.agentWorktreeFolders.contains { folder in
            let kept = folder.split(separator: "/").map(String.init)
            return kept.starts(with: relative) || relative.starts(with: kept)
        }
    }

    private static func components(of url: URL) -> [String] {
        url.standardizedFileURL.pathComponents.enumerated().compactMap { index, component in
            // Drop a trailing "/" component some URLs keep; the leading "/" stays as the root marker.
            (index > 0 && component == "/") ? nil : component
        }
    }

    private static func key(_ components: [String]) -> String {
        components.joined(separator: "\u{0}")
    }
}
