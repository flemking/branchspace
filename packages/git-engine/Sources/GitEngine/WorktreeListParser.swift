import Foundation

/// One non-bare worktree from `git worktree list --porcelain -z`.
struct WorktreeListEntry: Equatable, Sendable {
    let path: URL
    let branchName: String
    let isMainWorktree: Bool
}

/// Parses `git worktree list --porcelain -z`: NUL-terminated lines, each record ended by an empty line.
enum WorktreeListParser {
    static func parse(_ output: String) -> [WorktreeListEntry] {
        var entries: [WorktreeListEntry] = []
        var record: [Substring] = []
        var recordIndex = 0

        func finishRecord() {
            guard !record.isEmpty else { return }
            defer {
                record = []
                recordIndex += 1
            }
            // A bare repository has no working tree to inspect.
            guard !record.contains("bare"),
                  let worktreeLine = record.first(where: { $0.hasPrefix("worktree ") })
            else { return }
            let path = URL(fileURLWithPath: String(worktreeLine.dropFirst("worktree ".count)))
            let branchName = record.first(where: { $0.hasPrefix("branch refs/heads/") })
                .map { String($0.dropFirst("branch refs/heads/".count)) } ?? "HEAD"
            // Git always lists the main worktree first.
            entries.append(WorktreeListEntry(path: path, branchName: branchName, isMainWorktree: recordIndex == 0))
        }

        for line in output.split(separator: "\0", omittingEmptySubsequences: false) {
            if line.isEmpty {
                finishRecord()
            } else {
                record.append(line)
            }
        }
        finishRecord()
        return entries
    }
}
