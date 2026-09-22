import Foundation

struct SuggestedLocation: Identifiable, Equatable {
    let url: URL
    let title: String
    let detail: String
    let systemImage: String
    /// True for a location BranchSpace never probed (it lives inside Documents, Desktop, or Downloads):
    /// choosing it opens `NSOpenPanel`, and macOS may ask for folder access at that point.
    let requiresPermission: Bool

    init(url: URL, title: String, detail: String, systemImage: String, requiresPermission: Bool = false) {
        self.url = url
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
        self.requiresPermission = requiresPermission
    }

    var id: String { url.standardizedFileURL.path }

    var displayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
    }
}
