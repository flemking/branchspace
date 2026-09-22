import Foundation

/// System and personal folders a scan never descends into: `~/Library`, `~/.Trash`, `/System`, `/Library`,
/// `/private`, `/usr`, `/bin`, `/sbin` and `/Volumes`.
///
/// A location is only skipped when the scan root isn't itself that folder or inside it, so choosing
/// `~/Library/Developer/Projects` or a folder on an external volume still works. The decision is purely about
/// paths: a folder named `Library` anywhere else is an ordinary folder.
public struct ScanSkipList: Sendable {
    private let skippedPaths: Set<String>

    public init(scanRoot: URL, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let candidates = [
            homeDirectory.appendingPathComponent("Library", isDirectory: true),
            homeDirectory.appendingPathComponent(".Trash", isDirectory: true)
        ] + ["/System", "/Library", "/private", "/usr", "/bin", "/sbin", "/Volumes"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
        let rootComponents = Self.components(of: scanRoot)
        skippedPaths = Set(candidates.compactMap { candidate in
            let components = Self.components(of: candidate)
            let rootIsInside = rootComponents.count >= components.count
                && Array(rootComponents.prefix(components.count)) == components
            return rootIsInside ? nil : Self.key(components)
        })
    }

    /// True when `url` is one of the skipped folders (its contents are then never walked).
    public func shouldSkip(_ url: URL) -> Bool {
        skippedPaths.contains(Self.key(Self.components(of: url)))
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
