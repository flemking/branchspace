import Foundation
import Observation

/// An activated Pro license on this Mac.
struct ProLicense: Codable, Equatable, Sendable {
    var key: String
    var instanceID: String
    var customerName: String?
    var customerEmail: String?
    var activatedAt: Date
    /// When the server last confirmed the key. Pro keeps working offline; this only paces the next re-check.
    var lastValidatedAt: Date

    /// The key as shown in Settings: enough to recognize it, not enough to reuse it from a screenshot.
    var maskedKey: String {
        let tail = key.suffix(4)
        return "••••-••••-••••-\(tail)"
    }
}

/// Free or Pro, where the answer is saved, and the one-time free one-click Clean Up.
///
/// Pro is decided locally from the saved license, so it works offline. The server is contacted only to activate a key,
/// to re-check it about once a month (a refunded or disabled key then reverts to Free; being offline never does),
/// and to deactivate this Mac.
@MainActor
@Observable
final class LicenseStore {
    private(set) var license: ProLicense?
    private(set) var isWorking = false
    /// Whether the free one-click Clean Up has been used.
    private(set) var hasUsedFreeOneClick: Bool

    var isPro: Bool {
        #if DEBUG
        if let forced = Self.forcedEdition { return forced == "pro" }
        #endif
        return license != nil || isEarlyAccess
    }

    /// Every feature unlocked because nothing is sold (see `LicenseConfiguration.isSelling`).
    var isEarlyAccess: Bool { !configuration.isSelling }

    /// Whether a one-click Clean Up can start now: always with Pro, once without.
    var canUseOneClickCleanUp: Bool { isPro || !hasUsedFreeOneClick }

    let configuration: LicenseConfiguration
    private let api: LicenseAPI
    private let vault: LicenseVault
    private let defaults: UserDefaults
    private let now: () -> Date
    static let revalidationInterval: TimeInterval = 30 * 24 * 60 * 60
    private static let freeOneClickKey = "BranchSpace.pro.usedFreeOneClick"

    #if DEBUG
    /// `BRANCHSPACE_EDITION=pro|free` forces an edition in debug builds, for QA and screenshots.
    static let forcedEdition = ProcessInfo.processInfo.environment["BRANCHSPACE_EDITION"]
    #endif

    init(
        configuration: LicenseConfiguration = .fromBundle(),
        api: LicenseAPI = LemonSqueezyLicenseAPI(),
        vault: LicenseVault = FileLicenseVault(),
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init
    ) {
        self.configuration = configuration
        self.api = api
        self.vault = vault
        self.defaults = defaults
        self.now = now
        license = vault.load()
        hasUsedFreeOneClick = defaults.bool(forKey: Self.freeOneClickKey)
    }

    enum ActivationError: Error, Equatable, LocalizedError {
        case emptyKey
        case rejected(String)
        case wrongProduct
        case unreachable

        var errorDescription: String? {
            switch self {
            case .emptyKey: "Paste the license key from your purchase email."
            case .rejected(let reason): reason
            case .wrongProduct: "This key is for a different product. Use the BranchSpace Pro key from your purchase email."
            case .unreachable: LicenseAPIError.unreachable.errorDescription
            }
        }
    }

    /// Activates `rawKey` on this Mac and saves it. Throws with a message fit to show as is.
    func activate(_ rawKey: String, instanceName: String = Host.current().localizedName ?? "Mac") async throws(ActivationError) {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw .emptyKey }
        isWorking = true
        defer { isWorking = false }

        let reply: LicenseServerReply
        do {
            reply = try await api.activate(key: key, instanceName: instanceName)
        } catch {
            throw .unreachable
        }
        guard reply.succeeded, let instanceID = reply.instanceID else {
            throw .rejected(Self.message(for: reply))
        }
        if configuration.restrictsProduct, reply.storeID != configuration.storeID || reply.productID != configuration.productID {
            // Don't spend one of the buyer's activations on a key that can't unlock Pro here.
            _ = try? await api.deactivate(key: key, instanceID: instanceID)
            throw .wrongProduct
        }
        let date = now()
        let activated = ProLicense(
            key: key,
            instanceID: instanceID,
            customerName: reply.customerName,
            customerEmail: reply.customerEmail,
            activatedAt: date,
            lastValidatedAt: date
        )
        vault.save(activated)
        license = activated
    }

    /// Frees this Mac's activation so the key can be used on another Mac, and returns to Free. When the server can't
    /// be reached the license stays, so nothing is lost; the user can try again.
    func deactivate() async throws(ActivationError) {
        guard let license else { return }
        isWorking = true
        defer { isWorking = false }
        let reply: LicenseServerReply
        do {
            reply = try await api.deactivate(key: license.key, instanceID: license.instanceID)
        } catch {
            throw .unreachable
        }
        // An activation the server no longer knows about is as good as deactivated.
        let alreadyGone = reply.error?.localizedCaseInsensitiveContains("not found") == true
        guard reply.succeeded || alreadyGone else { throw .rejected(Self.message(for: reply)) }
        vault.clear()
        self.license = nil
    }

    /// Re-checks the key when the last check is older than a month. Only a definite answer changes anything: a
    /// refunded or disabled key reverts to Free; no connection keeps Pro.
    func revalidateIfDue() async {
        guard configuration.isSelling, let license, now().timeIntervalSince(license.lastValidatedAt) >= Self.revalidationInterval else { return }
        guard let reply = try? await api.validate(key: license.key, instanceID: license.instanceID) else { return }
        if reply.succeeded, reply.status != "disabled", reply.status != "expired" {
            var refreshed = license
            refreshed.lastValidatedAt = now()
            vault.save(refreshed)
            self.license = refreshed
        } else {
            vault.clear()
            self.license = nil
        }
    }

    /// Records that the free one-click Clean Up ran. Called only after a one-click cleanup actually moved something.
    func consumeFreeOneClick() {
        guard !isPro, !hasUsedFreeOneClick else { return }
        hasUsedFreeOneClick = true
        defaults.set(true, forKey: Self.freeOneClickKey)
    }

    private static func message(for reply: LicenseServerReply) -> String {
        if let usage = reply.activationUsage, let limit = reply.activationLimit, limit > 0, usage >= limit {
            return "This key is already active on \(limit) Mac\(limit == 1 ? "" : "s"). Deactivate it in BranchSpace on another Mac (Settings → License), then try again."
        }
        switch reply.status {
        case "disabled": return "This key has been disabled. If you think that's a mistake, reply to your purchase email."
        case "expired": return "This key has expired."
        default: break
        }
        if let error = reply.error, !error.isEmpty {
            return error.localizedCaseInsensitiveContains("not found")
                ? "That key wasn't recognized. Check it against your purchase email — it looks like XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX."
                : error.prefix(1).uppercased() + error.dropFirst()
        }
        return "That key couldn't be activated."
    }
}

/// Where the activated license is kept.
protocol LicenseVault: Sendable {
    func load() -> ProLicense?
    func save(_ license: ProLicense)
    func clear()
}

/// Keeps the license in Application Support. Not the Keychain: an ad-hoc signed app gets a new identity with every
/// update, and the Keychain would ask for a password after each one.
struct FileLicenseVault: LicenseVault {
    var url: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("BranchSpace", isDirectory: true)
        .appendingPathComponent("license.json")

    func load() -> ProLicense? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ProLicense.self, from: data)
    }

    func save(_ license: ProLicense) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(license) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
