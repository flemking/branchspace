import Foundation

struct SecurityScopedBookmarkStore {
    private let defaults: UserDefaults
    private let key = "BranchSpace.selectedProjectRootBookmark"
    private let fallbackKey = "BranchSpace.selectedProjectRootBookmark.fallback"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func save(root: URL) throws {
        let data = try root.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        defaults.set(data, forKey: key)

        // The local SwiftPM app is ad-hoc bundled during development and cannot
        // always resolve a security-scoped bookmark after relaunch. Keep a plain
        // bookmark as a development-safe fallback; signed sandboxed builds use
        // the scoped bookmark above.
        let fallback = try root.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        defaults.set(fallback, forKey: fallbackKey)
    }

    func resolve() -> URL? {
        if let data = defaults.data(forKey: key), let root = resolve(data: data) {
            return root
        }
        guard let fallback = defaults.data(forKey: fallbackKey) else { return nil }
        var isStale = false
        return try? URL(
            resolvingBookmarkData: fallback,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )
    }

    private func resolve(data: Data) -> URL? {
        var isStale = false
        return try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope, .withoutUI],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )
    }

    func remove() {
        defaults.removeObject(forKey: key)
        defaults.removeObject(forKey: fallbackKey)
    }
}
