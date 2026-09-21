import Foundation

public struct ScanSnapshot: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let root: URL
    public let scannedAt: Date
    public let projectCount: Int
    public let repositoryCount: Int
    public let payload: Data?

    public init(
        id: String = UUID().uuidString,
        root: URL,
        scannedAt: Date,
        projectCount: Int,
        repositoryCount: Int,
        payload: Data? = nil
    ) {
        self.id = id
        self.root = root
        self.scannedAt = scannedAt
        self.projectCount = projectCount
        self.repositoryCount = repositoryCount
        self.payload = payload
    }
}

public struct CleanupManifest: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let receiptID: String
    public let projectID: String
    public let createdAt: Date
    public let paths: [String]

    public init(
        id: String = UUID().uuidString,
        receiptID: String,
        projectID: String,
        createdAt: Date,
        paths: [String]
    ) {
        self.id = id
        self.receiptID = receiptID
        self.projectID = projectID
        self.createdAt = createdAt
        self.paths = paths
    }
}

public struct SafetyRuleRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let generatedNames: [String]
    public let createdAt: Date
    public let enabled: Bool

    public init(
        id: String = UUID().uuidString,
        name: String,
        generatedNames: [String],
        createdAt: Date = Date(),
        enabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.generatedNames = generatedNames
        self.createdAt = createdAt
        self.enabled = enabled
    }
}

public struct ScanScheduleRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let root: URL
    public let intervalSeconds: Int
    public let enabled: Bool
    public let createdAt: Date

    public init(
        id: String = UUID().uuidString,
        root: URL,
        intervalSeconds: Int,
        enabled: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.root = root
        self.intervalSeconds = intervalSeconds
        self.enabled = enabled
        self.createdAt = createdAt
    }
}

public struct OfflineEntitlementRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let payload: Data
    public let verifiedAt: Date

    public init(id: String, payload: Data, verifiedAt: Date = Date()) {
        self.id = id
        self.payload = payload
        self.verifiedAt = verifiedAt
    }
}
