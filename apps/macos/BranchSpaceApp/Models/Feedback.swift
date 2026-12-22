import Foundation

/// Feedback travels by email that the person writes and sends themselves: BranchSpace sends nothing on its own. The
/// draft only carries the app and macOS version, so a reply can say whether an update fixes it.
enum Feedback {
    static let address = "jb@webxify.com"
    static let website = URL(string: "https://branchspace.flemking.com")!

    static func mailURL(version: String, build: String, system: String) -> URL {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        components.queryItems = [
            URLQueryItem(name: "subject", value: "BranchSpace feedback"),
            URLQueryItem(name: "body", value: "\n\n\n—\nBranchSpace \(version) (\(build))\n\(system)"),
        ]
        return components.url!
    }

    /// The draft for this copy of BranchSpace.
    static func mailURL(bundle: Bundle = .main, processInfo: ProcessInfo = .processInfo) -> URL {
        let info = bundle.infoDictionary
        let version = processInfo.operatingSystemVersion
        return mailURL(
            version: info?["CFBundleShortVersionString"] as? String ?? "?",
            build: info?["CFBundleVersion"] as? String ?? "?",
            system: "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        )
    }
}
