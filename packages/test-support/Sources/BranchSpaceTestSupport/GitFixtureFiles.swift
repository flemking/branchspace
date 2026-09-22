import Foundation

/// File and commit helpers for building Git fixtures: generated folders, ignore rules, tracked and force-added files.
extension ShellGitRepository {
    /// Writes `byteCount` bytes to `relativePath` under `root`, creating intermediate folders.
    public static func write(_ relativePath: String, byteCount: Int = 16, in root: URL) throws {
        try write(Data(repeating: 1, count: byteCount), to: relativePath, in: root)
    }

    /// Writes `text` to `relativePath` under `root` (for example a `.gitignore`), creating intermediate folders.
    public static func write(_ relativePath: String, text: String, in root: URL) throws {
        try write(Data(text.utf8), to: relativePath, in: root)
    }

    /// Stages `paths` and commits them. `force` adds paths even when the ignore rules exclude them (`git add -f`).
    public static func commit(_ paths: [String], force: Bool = false, at repository: URL) throws {
        try git(["add"] + (force ? ["-f"] : []) + ["--"] + paths, at: repository)
        try git(["commit", "-q", "-m", "Fixture commit"], at: repository)
    }

    private static func write(_ data: Data, to relativePath: String, in root: URL) throws {
        let file = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
    }
}
