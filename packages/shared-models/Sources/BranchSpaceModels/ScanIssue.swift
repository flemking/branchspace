import Foundation

/// A path a scan skipped, and why. Issues never abort a scan.
public struct ScanIssue: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case gitFailed
        case staleWorktree
        case unreadable
        case permissionDenied
    }

    public let id: String
    public let path: URL
    public let kind: Kind
    public let message: String

    public init(path: URL, kind: Kind, message: String) {
        let path = path.standardizedFileURL
        self.id = "\(kind.rawValue):\(path.path)"
        self.path = path
        self.kind = kind
        self.message = message
    }

    private enum CodingKeys: String, CodingKey {
        case id, path, kind, message
    }

    /// Decodes issues saved before issue kinds existed as `.unreadable`. The id is derived from kind and path,
    /// so it is recomputed rather than read; that also upgrades ids saved in the older path-only form.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            path: try container.decode(URL.self, forKey: .path),
            kind: try container.decodeIfPresent(Kind.self, forKey: .kind) ?? .unreadable,
            message: try container.decode(String.self, forKey: .message)
        )
    }
}
