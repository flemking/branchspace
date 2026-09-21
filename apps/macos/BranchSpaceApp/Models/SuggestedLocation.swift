import Foundation

struct SuggestedLocation: Identifiable, Equatable {
    let url: URL
    let title: String
    let detail: String
    let systemImage: String

    var id: String { url.standardizedFileURL.path }

    var displayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
    }
}
