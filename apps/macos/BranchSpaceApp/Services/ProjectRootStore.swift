import Foundation

/// Persists the user's chosen project root so BranchSpace can find it again after a relaunch.
///
/// BranchSpace ships Developer ID, notarized, with no App Sandbox, so it does not need — and no longer
/// keeps — a security-scoped bookmark: a plain bookmark plus the raw path as a last-resort fallback is
/// enough. Earlier installs saved a security-scoped bookmark; `resolve()` migrates that away the first
/// time it succeeds.
struct ProjectRootStore {
    private let defaults: UserDefaults

    /// Regular (non-security-scoped) bookmark. Reuses the key earlier installs used for their
    /// development-safe fallback bookmark, since that bookmark was already in the new format.
    private let bookmarkKey = "BranchSpace.selectedProjectRootBookmark.fallback"
    /// The plain path, kept as a last-resort fallback if the bookmark itself cannot be resolved
    /// (for example, after the bookmark format changes underneath us).
    private let pathKey = "BranchSpace.selectedProjectRootPath"
    /// Earlier installs' security-scoped bookmark. Only ever read, to migrate old installs.
    private let legacyScopedKey = "BranchSpace.selectedProjectRootBookmark"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func save(root: URL) throws {
        defaults.set(root.path, forKey: pathKey)
        let data = try root.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        defaults.set(data, forKey: bookmarkKey)
    }

    func resolve() -> URL? {
        if let data = defaults.data(forKey: bookmarkKey), let root = resolve(bookmarkData: data) {
            return root
        }

        // Migration: an earlier install may only have the old security-scoped bookmark. Resolve it
        // without .withSecurityScope (this build never requests that scope) and re-save in the new
        // format so future launches take the fast path above.
        if let legacyData = defaults.data(forKey: legacyScopedKey), let root = resolve(bookmarkData: legacyData) {
            try? save(root: root)
            return root
        }

        // Last resort: the plain path, if the folder is still there.
        if let path = defaults.string(forKey: pathKey) {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
                let root = URL(fileURLWithPath: path, isDirectory: true)
                try? save(root: root)
                return root
            }
        }

        return nil
    }

    private func resolve(bookmarkData data: Data) -> URL? {
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            return nil
        }
        if isStale {
            try? save(root: url)
        }
        return url
    }

    func remove() {
        defaults.removeObject(forKey: bookmarkKey)
        defaults.removeObject(forKey: pathKey)
        defaults.removeObject(forKey: legacyScopedKey)
    }
}
