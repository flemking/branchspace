import Foundation
import BranchSpaceModels
import StorageEngine

/// Decides which top-level entries of a project are generated data that cleanup may move, and why every other
/// matching entry is excluded.
///
/// This is the single source of truth for cleanup eligibility. The scanner runs it to build
/// `ProjectRecord.generatedItems`; execution must run it again right before touching each candidate.
///
/// An entry whose name matches a `GeneratedDataRules` rule is eligible only if every check passes, in this order
/// (the first failure is recorded):
/// 1. it is a real directory, examined without following links;
/// 2. it is inside the project boundary and not a protected name;
/// 3. it contains no nested Git repository or worktree, and everything inside it could be read;
/// 4. when the project root is the top level of a Git working tree: no file beneath it is tracked, and a Tier B
///    entry is ignored by the repository;
/// 5. when the project root is inside a working tree but below its top level: no file beneath it is tracked, and
///    only Tier A entries stay eligible;
/// 6. when Git finds no repository at all: only Tier A entries stay eligible.
///
/// Tracked content never qualifies, whichever case applies.
///
/// When Git can't answer, every entry that reached the Git checks is excluded as unverified — an error never
/// counts as "untracked" or "ignored".
public struct GeneratedDataClassifier: Sendable {
    public let projectRoot: URL
    public let customGeneratedNames: Set<String>
    /// Answers the Git questions. `nil` means Git can't be consulted, so no entry can be verified.
    public let gitProvider: (any GitTrackingProviding)?
    private let boundary: ProjectBoundary

    public init(projectRoot: URL, customGeneratedNames: Set<String> = [], gitProvider: (any GitTrackingProviding)?) {
        self.projectRoot = projectRoot.standardizedFileURL
        self.customGeneratedNames = Set(customGeneratedNames.map { $0.lowercased() })
        self.gitProvider = gitProvider
        self.boundary = ProjectBoundary(projectRoot: projectRoot)
    }

    /// Lists the project root's top-level entries, measures the project, and classifies every matching entry.
    public func classifyProject(measurer: StorageMeasurer = StorageMeasurer()) throws -> [GeneratedItem] {
        let entries = try FileManager.default.contentsOfDirectory(at: projectRoot, includingPropertiesForKeys: nil, options: [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return classify(entries: entries, measurement: try measurer.measure(root: projectRoot))
    }

    /// Re-checks one top-level entry right before cleanup touches it, and returns why it must be left alone, or
    /// nil when it is still eligible.
    ///
    /// Only this entry is walked: a `.git` anywhere inside it (itself included) is a nested repository, and
    /// contents that can't be read make it unverified. Git is then asked about this entry alone. Anything that
    /// can't be checked fails closed as `.unverified`.
    public func revalidate(entry: URL, measurer: StorageMeasurer = StorageMeasurer()) -> GeneratedItemExclusion? {
        let entry = entry.standardizedFileURL
        let name = entry.lastPathComponent
        var nested: Set<String> = []
        var unreadable: Set<String> = []
        if EntryType(of: entry) == .directory {
            do {
                let children = try FileManager.default.contentsOfDirectory(atPath: entry.path)
                let measurement = try measurer.measure(root: entry)
                if children.contains(where: { $0.lowercased() == ".git" }) || !measurement.nestedRepositoryNames.isEmpty {
                    nested.insert(name.lowercased())
                }
                if !measurement.unreadableEntryNames.isEmpty {
                    unreadable.insert(name.lowercased())
                }
            } catch {
                unreadable.insert(name.lowercased())
            }
        }
        let items = classify(
            entries: [entry],
            allocatedBytesByName: [:],
            nestedRepositoryNames: nested,
            unreadableEntryNames: unreadable
        )
        guard let item = items.first else {
            return GeneratedItemExclusion(code: .unverified, message: "BranchSpace couldn't re-check this folder.")
        }
        return item.exclusion
    }

    /// Classifies `entries` (top-level entries of the project root) using an existing measurement of the project.
    public func classify(entries: [URL], measurement: StorageMeasurement) -> [GeneratedItem] {
        classify(
            entries: entries,
            allocatedBytesByName: measurement.generatedAllocatedBytes,
            nestedRepositoryNames: measurement.nestedRepositoryNames,
            unreadableEntryNames: measurement.unreadableEntryNames
        )
    }

    /// Classifies `entries` (top-level entries of the project root). Entries whose names match no rule, or that no
    /// longer exist, are left out; every other entry is returned, eligible or with its exclusion.
    ///
    /// - Parameters:
    ///   - allocatedBytesByName: allocated bytes per top-level entry, keyed by lowercased name.
    ///   - nestedRepositoryNames: lowercased names of top-level entries that contain a `.git` file or folder.
    ///   - unreadableEntryNames: lowercased names of top-level entries with contents the measurement couldn't read.
    public func classify(
        entries: [URL],
        allocatedBytesByName: [String: UInt64],
        nestedRepositoryNames: Set<String>,
        unreadableEntryNames: Set<String>
    ) -> [GeneratedItem] {
        var matches: [Match] = []
        for entry in entries {
            let name = entry.lastPathComponent
            guard let rule = GeneratedDataRules.rule(forEntryName: name, customNames: customGeneratedNames) else { continue }
            let type = EntryType(of: entry)
            guard type != .missing else { continue }
            matches.append(Match(
                name: name,
                rule: rule,
                isDirectory: type == .directory,
                bytes: allocatedBytesByName[name.lowercased()] ?? 0,
                exclusion: localExclusion(
                    for: entry,
                    type: type,
                    nestedRepositoryNames: nestedRepositoryNames,
                    unreadableEntryNames: unreadableEntryNames
                )
            ))
        }

        let verifiable = matches.indices.filter { matches[$0].exclusion == nil }
        if !verifiable.isEmpty {
            let exclusions: [GeneratedItemExclusion?]
            do {
                exclusions = try gitExclusions(for: verifiable.map { matches[$0] })
            } catch {
                let unverified = Self.unverified(Self.reason(for: error))
                exclusions = Array(repeating: unverified, count: verifiable.count)
            }
            for (index, exclusion) in zip(verifiable, exclusions) {
                matches[index].exclusion = exclusion
            }
        }

        return matches.map {
            GeneratedItem(relativePath: $0.name, kind: $0.rule.kind, bytes: $0.bytes, isDirectory: $0.isDirectory, exclusion: $0.exclusion)
        }
    }

    // MARK: - Checks

    private struct Match {
        let name: String
        let rule: GeneratedDataRule
        let isDirectory: Bool
        let bytes: UInt64
        var exclusion: GeneratedItemExclusion?
    }

    /// Checks 1–3, which need only the file system.
    private func localExclusion(
        for entry: URL,
        type: EntryType,
        nestedRepositoryNames: Set<String>,
        unreadableEntryNames: Set<String>
    ) -> GeneratedItemExclusion? {
        switch type {
        case .symbolicLink:
            return GeneratedItemExclusion(code: .symbolicLink, message: "Symbolic links are never followed during cleanup.")
        case .other, .missing:
            return GeneratedItemExclusion(code: .notADirectory, message: "Is a file, not a folder — only generated folders are cleaned.")
        case .directory:
            break
        }
        // Resolve the parent only: the entry itself is a real directory, and its own location is what gets moved.
        let located = entry.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
            .appendingPathComponent(entry.lastPathComponent)
        guard boundary.isTopLevelEntry(located) else {
            return GeneratedItemExclusion(code: .outsideProject, message: ProjectBoundary.outsideReason)
        }
        if boundary.isProtected(located) {
            return GeneratedItemExclusion(code: .protectedName, message: boundary.protectionReason(for: located))
        }
        if nestedRepositoryNames.contains(entry.lastPathComponent.lowercased()) {
            return GeneratedItemExclusion(code: .nestedRepository, message: "Contains a nested Git repository.")
        }
        if unreadableEntryNames.contains(entry.lastPathComponent.lowercased()) {
            // An unread folder may hide a nested repository, so nothing about the entry can be vouched for.
            return GeneratedItemExclusion(code: .unverified, message: "Couldn't read everything inside this folder.")
        }
        return nil
    }

    /// Checks 4–6 for `matches`, in order. Throws when Git can't answer any question, so the caller can exclude all
    /// of them as unverified; a partial answer is never used.
    private func gitExclusions(for matches: [Match]) throws -> [GeneratedItemExclusion?] {
        guard let gitProvider else { throw MissingGitProvider() }

        let notInGit = GeneratedItemExclusion(
            code: .notIgnoredByGit,
            message: "Not in a Git repository, so BranchSpace can't confirm this folder is generated."
        )
        switch try gitProvider.workingTreeLocation(of: projectRoot) {
        case .notInRepository:
            return matches.map { $0.rule.tier == .buildOutputs ? notInGit : nil }

        case .insideWorkingTree:
            let insideLargerRepository = GeneratedItemExclusion(
                code: .notIgnoredByGit,
                message: "Inside a larger Git repository, so BranchSpace can't confirm this folder is generated."
            )
            // A subfolder of some repository (say `apps/web`, or a GitHub Action that commits `node_modules`):
            // its ignore rules aren't checked, so Tier B stays excluded, but tracked content must still be found.
            let trackedCounts = try gitProvider.trackedFileCounts(in: projectRoot, entryNames: matches.map(\.name))
            return try matches.map { match in
                if let tracked = try Self.trackedExclusion(trackedCounts[match.name]) { return tracked }
                return match.rule.tier == .buildOutputs ? insideLargerRepository : nil
            }

        case .topLevel:
            let trackedCounts = try gitProvider.trackedFileCounts(in: projectRoot, entryNames: matches.map(\.name))
            let buildOutputNames = matches.filter { $0.rule.tier == .buildOutputs }.map(\.name)
            let ignoredNames = buildOutputNames.isEmpty
                ? []
                : try gitProvider.ignoredEntryNames(in: projectRoot, entryNames: buildOutputNames)
            return try matches.map { match in
                if let tracked = try Self.trackedExclusion(trackedCounts[match.name]) { return tracked }
                if match.rule.tier == .buildOutputs, !ignoredNames.contains(match.name) {
                    return GeneratedItemExclusion(code: .notIgnoredByGit, message: "Not listed in .gitignore — it may contain source files.")
                }
                return nil
            }
        }
    }

    /// `.trackedByGit` when Git tracks files beneath the entry; throws when Git gave no count for it.
    private static func trackedExclusion(_ trackedCount: Int?) throws -> GeneratedItemExclusion? {
        guard let trackedCount else { throw MissingGitAnswer() }
        guard trackedCount > 0 else { return nil }
        let files = trackedCount == 1 ? "file" : "files"
        return GeneratedItemExclusion(code: .trackedByGit, message: "Contains \(trackedCount) \(files) tracked by Git.")
    }

    // MARK: - Unverified

    private struct MissingGitProvider: Error, LocalizedError {
        var errorDescription: String? { "BranchSpace wasn't given a way to run Git" }
    }

    private struct MissingGitAnswer: Error, LocalizedError {
        var errorDescription: String? { "Git didn't report on every folder" }
    }

    private static func unverified(_ reason: String) -> GeneratedItemExclusion {
        GeneratedItemExclusion(code: .unverified, message: "Couldn't check Git: \(reason).")
    }

    /// The error's description without trailing punctuation, so it reads as one sentence in the message.
    private static func reason(for error: any Error) -> String {
        var reason = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = reason.last, last == "." || last == "!" {
            reason.removeLast()
        }
        return reason.isEmpty ? "unknown error" : reason
    }
}
