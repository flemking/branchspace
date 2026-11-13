import Foundation

/// "1,2 GB" — the byte count as Finder shows it.
func branchSpaceFormatBytes(_ bytes: UInt64) -> String {
    // The formatter spells zero "Zero KB"; axes and totals read better as a number.
    bytes == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
}

/// "3 days ago", or "No activity" for a project with no recorded source activity.
func branchSpaceActivity(_ date: Date) -> String {
    guard date != .distantPast else { return "No activity" }
    return date.formatted(.relative(presentation: .named))
}

/// The path with the home folder shortened to `~`.
func branchSpaceCompactPath(_ url: URL) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
}
