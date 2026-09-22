import Foundation
import GitEngine
import SafetyEngine

/// Answers `GitTrackingProviding` questions with the hardened Git runner: one `rev-parse`, one `ls-files` and one
/// `check-ignore` per project at most.
///
/// Any answer Git can't give cleanly throws, so `GeneratedDataClassifier` excludes the affected items as unverified.
public struct GitCLITrackingProvider: GitTrackingProviding {
    private let runner: GitCommandRunner

    public init(runner: GitCommandRunner = GitCommandRunner()) {
        self.runner = runner
    }

    public func workingTreeLocation(of directory: URL) throws -> WorkingTreeLocation {
        let result = try runner.execute(["rev-parse", "--show-toplevel"], at: directory)
        if result.status == 128, result.stderr.contains("not a git repository") {
            // A folder with its own `.git` that Git rejects (a broken worktree link, say) may still hold tracked
            // files, so only a folder without one is known not to be under Git.
            guard !Self.hasGitEntry(directory) else {
                throw Self.failure(result, fallback: "Git couldn't read this folder's repository.")
            }
            return .notInRepository
        }
        guard result.status == 0 else {
            throw Self.failure(result, fallback: "Git couldn't locate this folder's repository.")
        }
        var topLevel = result.stdout
        if topLevel.hasSuffix("\n") { topLevel.removeLast() }
        // Git reports physical paths (/private/var/…) while URLs may keep symlinks (/var/…), so compare both resolved.
        guard !topLevel.isEmpty,
              let reportedRoot = Self.canonicalPath(topLevel),
              let directoryPath = Self.canonicalPath(directory.path)
        else {
            throw GitEngineError.commandFailed("Git reported a repository location BranchSpace couldn’t resolve.")
        }
        return reportedRoot == directoryPath ? .topLevel : .insideWorkingTree
    }

    public func trackedFileCounts(in directory: URL, entryNames: [String]) throws -> [String: Int] {
        guard !entryNames.isEmpty else { return [:] }
        // Pathspecs and output are relative to `directory`, which may be a subfolder of the working tree.
        // `literal` so names are never globs; `icase` so a folder whose case differs from the index (possible on
        // case-insensitive volumes) still matches its tracked files.
        let pathspecs = entryNames.map { ":(literal,icase)" + $0 }
        let result = try runner.execute(["ls-files", "-z", "--"] + pathspecs, at: directory)
        guard result.status == 0 else {
            throw Self.failure(result, fallback: "Git couldn’t list the tracked files.")
        }
        return Self.trackedFileCounts(fromNULSeparatedPaths: result.stdout, entryNames: entryNames)
    }

    public func ignoredEntryNames(in workingTree: URL, entryNames: [String]) throws -> Set<String> {
        guard !entryNames.isEmpty else { return [] }
        // `check-ignore` accepts `-z` only with `--stdin`, which the runner doesn't provide, so this reads its
        // default output: one ignored path per line, C-quoted when it contains special characters. Paths matched
        // only by a negated (`!`) pattern are not printed. Exit 1 means nothing is ignored.
        let result = try runner.execute(["check-ignore", "--"] + entryNames, at: workingTree)
        guard result.status == 0 || result.status == 1 else {
            throw Self.failure(result, fallback: "Git couldn’t read the ignore rules.")
        }
        return try Self.ignoredEntryNames(fromCheckIgnoreOutput: result.stdout, entryNames: entryNames)
    }

    // MARK: - Parsing

    /// Counts NUL-separated paths (relative to the queried folder) by their first component. Names match case-insensitively, so a
    /// tracked file is never missed because of case; counting it for a same-named sibling only excludes more.
    static func trackedFileCounts(fromNULSeparatedPaths output: String, entryNames: [String]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for name in entryNames { counts[name] = 0 }
        for path in output.split(separator: "\0", omittingEmptySubsequences: true) {
            guard let firstComponent = path.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first else { continue }
            let key = firstComponent.lowercased()
            for name in counts.keys where name.lowercased() == key {
                counts[name, default: 0] += 1
            }
        }
        return counts
    }

    /// The entry names printed by `git check-ignore`. A line naming anything that wasn't asked about means the
    /// output isn't understood, so this throws instead of guessing.
    static func ignoredEntryNames(fromCheckIgnoreOutput output: String, entryNames: [String]) throws -> Set<String> {
        var ignored = Set<String>()
        for line in output.split(separator: "\n", omittingEmptySubsequences: true) {
            let path = line.hasPrefix("\"") ? try unquoted(String(line)) : String(line)
            guard let name = entryNames.first(where: { $0 == path }) else {
                throw GitEngineError.commandFailed("Git reported an ignore result BranchSpace didn’t ask for.")
            }
            ignored.insert(name)
        }
        return ignored
    }

    /// Decodes a path Git C-quoted (`"…"` with backslash and octal escapes).
    static func unquoted(_ quoted: String) throws -> String {
        let malformed = GitEngineError.commandFailed("Git printed a quoted path BranchSpace couldn’t decode.")
        let bytes = Array(quoted.utf8)
        guard bytes.count >= 2, bytes.first == UInt8(ascii: "\""), bytes.last == UInt8(ascii: "\"") else { throw malformed }
        var decoded: [UInt8] = []
        var index = 1
        let end = bytes.count - 1
        while index < end {
            let byte = bytes[index]
            guard byte == UInt8(ascii: "\\") else {
                decoded.append(byte)
                index += 1
                continue
            }
            guard index + 1 < end else { throw malformed }
            let escape = bytes[index + 1]
            switch escape {
            case UInt8(ascii: "a"): decoded.append(0x07)
            case UInt8(ascii: "b"): decoded.append(0x08)
            case UInt8(ascii: "t"): decoded.append(0x09)
            case UInt8(ascii: "n"): decoded.append(0x0A)
            case UInt8(ascii: "v"): decoded.append(0x0B)
            case UInt8(ascii: "f"): decoded.append(0x0C)
            case UInt8(ascii: "r"): decoded.append(0x0D)
            case UInt8(ascii: "\""), UInt8(ascii: "\\"): decoded.append(escape)
            case UInt8(ascii: "0")...UInt8(ascii: "3"):
                guard index + 3 < end else { throw malformed }
                var value = 0
                for digit in bytes[(index + 1)...(index + 3)] {
                    guard (UInt8(ascii: "0")...UInt8(ascii: "7")).contains(digit) else { throw malformed }
                    value = value * 8 + Int(digit - UInt8(ascii: "0"))
                }
                decoded.append(UInt8(value))
                index += 4
                continue
            default:
                throw malformed
            }
            index += 2
        }
        guard let string = String(bytes: decoded, encoding: .utf8) else { throw malformed }
        return string
    }

    // MARK: - Helpers

    private static func failure(_ result: GitResult, fallback: String) -> GitEngineError {
        let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return .commandFailed(message.isEmpty ? fallback : message)
    }

    private static func hasGitEntry(_ directory: URL) -> Bool {
        var status = stat()
        return lstat(directory.appendingPathComponent(".git").path, &status) == 0
    }

    private static func canonicalPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
