import Foundation

/// Feedback travels by email that the person writes and sends themselves: BranchSpace sends nothing on its own. The
/// draft only carries the app version, edition and macOS version, so a reply can say whether an update fixes it.
enum Feedback {
    static let address = "jb@webxify.com"
    static let website = URL(string: "https://branchspace.flemking.com")!

    static func mailURL(version: String, build: String, edition: String, system: String) -> URL {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        components.queryItems = [
            URLQueryItem(name: "subject", value: "BranchSpace feedback"),
            URLQueryItem(name: "body", value: "\n\n\n—\nBranchSpace \(version) (\(build)) · \(edition)\n\(system)"),
        ]
        return components.url!
    }

    /// The draft for this copy of BranchSpace.
    static func mailURL(isPro: Bool, bundle: Bundle = .main, processInfo: ProcessInfo = .processInfo) -> URL {
        let info = bundle.infoDictionary
        let version = processInfo.operatingSystemVersion
        return mailURL(
            version: info?["CFBundleShortVersionString"] as? String ?? "?",
            build: info?["CFBundleVersion"] as? String ?? "?",
            edition: isPro ? "Pro" : "Free",
            system: "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        )
    }
}
