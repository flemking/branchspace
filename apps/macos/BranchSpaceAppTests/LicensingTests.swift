import Foundation
import Testing
import SafetyEngine
import BranchSpaceModels
import DeveloperData
@testable import BranchSpaceApp

// MARK: - Fakes

/// A scripted license server that records every call.
private final class FakeLicenseAPI: LicenseAPI, @unchecked Sendable {
    enum Call: Equatable { case activate(String), validate(String), deactivate(String) }
    private let lock = NSLock()
    private var _calls: [Call] = []
    var calls: [Call] { lock.withLock { _calls } }

    var activateReply: Result<LicenseServerReply, Error> = .success(.activated())
    var validateReply: Result<LicenseServerReply, Error> = .success(LicenseServerReply(succeeded: true, status: "active"))
    var deactivateReply: Result<LicenseServerReply, Error> = .success(LicenseServerReply(succeeded: true))

    func activate(key: String, instanceName: String) async throws -> LicenseServerReply {
        lock.withLock { _calls.append(.activate(key)) }
        return try activateReply.get()
    }

    func validate(key: String, instanceID: String) async throws -> LicenseServerReply {
        lock.withLock { _calls.append(.validate(key)) }
        return try validateReply.get()
    }

    func deactivate(key: String, instanceID: String) async throws -> LicenseServerReply {
        lock.withLock { _calls.append(.deactivate(key)) }
        return try deactivateReply.get()
    }
}

private final class MemoryVault: LicenseVault, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: ProLicense?
    init(_ license: ProLicense? = nil) { stored = license }
    func load() -> ProLicense? { lock.withLock { stored } }
    func save(_ license: ProLicense) { lock.withLock { stored = license } }
    func clear() { lock.withLock { stored = nil } }
}

private extension LicenseServerReply {
    static func activated(store: Int = 11, product: Int = 22) -> LicenseServerReply {
        LicenseServerReply(
            succeeded: true, status: "active", activationLimit: 3, activationUsage: 1,
            instanceID: "instance-1", storeID: store, productID: product,
            customerName: "Ada", customerEmail: "ada@example.com"
        )
    }
}

private let configured = LicenseConfiguration(storeID: 11, productID: 22, checkoutURL: URL(string: "https://example.com/buy")!)
private let key = "38B1460A-5104-4067-A91D-77B872934D51"

private func license(validatedDaysAgo days: Double, now: Date) -> ProLicense {
    ProLicense(key: key, instanceID: "instance-1", activatedAt: now.addingTimeInterval(-days * 86_400), lastValidatedAt: now.addingTimeInterval(-days * 86_400))
}

// MARK: - License store

@MainActor
@Suite("Licensing", .serialized)
struct LicenseStoreTests {
    @Test("a valid key for our product activates Pro and is saved")
    func activates() async throws {
        let defaults = TemporaryDefaults()
        defer { defaults.remove() }
        let api = FakeLicenseAPI()
        let vault = MemoryVault()
        let store = LicenseStore(configuration: configured, api: api, vault: vault, defaults: defaults.defaults)
        #expect(!store.isPro)

        try await store.activate("  \(key)\n", instanceName: "Test Mac")

        #expect(store.isPro)
        #expect(api.calls == [.activate(key)], "the key is trimmed before it's sent")
        #expect(vault.load()?.instanceID == "instance-1")
        #expect(vault.load()?.customerEmail == "ada@example.com")
        #expect(store.license?.maskedKey == "••••-••••-••••-4D51")
    }

    @Test("a key from another product is refused and its activation handed back")
    func wrongProduct() async throws {
        let defaults = TemporaryDefaults()
        defer { defaults.remove() }
        let api = FakeLicenseAPI()
        api.activateReply = .success(.activated(store: 11, product: 99))
        let store = LicenseStore(configuration: configured, api: api, vault: MemoryVault(), defaults: defaults.defaults)

        await #expect(throws: LicenseStore.ActivationError.wrongProduct) {
            try await store.activate(key, instanceName: "Test Mac")
        }
        #expect(!store.isPro)
        #expect(api.calls == [.activate(key), .deactivate(key)])
    }

    @Test("an unknown key, a spent key and an empty field each get a plain explanation")
    func rejections() async throws {
        let defaults = TemporaryDefaults()
        defer { defaults.remove() }
        let api = FakeLicenseAPI()
        let store = LicenseStore(configuration: configured, api: api, vault: MemoryVault(), defaults: defaults.defaults)

        api.activateReply = .success(LicenseServerReply(succeeded: false, error: "license_key not found."))
        await #expect(throws: LicenseStore.ActivationError.self) { try await store.activate(key, instanceName: "Mac") }
        do { try await store.activate(key, instanceName: "Mac") } catch {
            #expect(error.localizedDescription.contains("wasn't recognized"))
        }

        api.activateReply = .success(LicenseServerReply(succeeded: false, error: "This license key has reached the activation limit.", status: "active", activationLimit: 3, activationUsage: 3))
        do { try await store.activate(key, instanceName: "Mac") } catch {
            #expect(error.localizedDescription.contains("already active on 3 Macs"))
        }

        await #expect(throws: LicenseStore.ActivationError.emptyKey) { try await store.activate("   ", instanceName: "Mac") }
        #expect(!store.isPro)
    }

    @Test("no connection while activating says so and changes nothing")
    func unreachable() async throws {
        let defaults = TemporaryDefaults()
        defer { defaults.remove() }
        let api = FakeLicenseAPI()
        api.activateReply = .failure(LicenseAPIError.unreachable)
        let store = LicenseStore(configuration: configured, api: api, vault: MemoryVault(), defaults: defaults.defaults)

        await #expect(throws: LicenseStore.ActivationError.unreachable) { try await store.activate(key, instanceName: "Mac") }
        #expect(!store.isPro)
    }

    @Test("before Pro is on sale, everyone has every feature (early access)")
    func earlyAccess() {
        let defaults = TemporaryDefaults()
        defer { defaults.remove() }
        let open = LicenseConfiguration(storeID: 0, productID: 0, checkoutURL: LicenseConfiguration.fallbackCheckoutURL)
        let store = LicenseStore(configuration: open, api: FakeLicenseAPI(), vault: MemoryVault(), defaults: defaults.defaults)
        #expect(store.isEarlyAccess)
        #expect(store.isPro)
        store.consumeFreeOneClick()
        #expect(!store.hasUsedFreeOneClick, "early access doesn't spend the free one-click")

        let selling = LicenseStore(configuration: configured, api: FakeLicenseAPI(), vault: MemoryVault(), defaults: defaults.defaults)
        #expect(!selling.isEarlyAccess)
        #expect(!selling.isPro)
    }

    @Test("before the store is configured, any valid key activates")
    func unconfiguredStore() async throws {
        let defaults = TemporaryDefaults()
        defer { defaults.remove() }
        let api = FakeLicenseAPI()
        api.activateReply = .success(.activated(store: 5, product: 6))
        let open = LicenseConfiguration(storeID: 0, productID: 0, checkoutURL: LicenseConfiguration.fallbackCheckoutURL)
        let store = LicenseStore(configuration: open, api: api, vault: MemoryVault(), defaults: defaults.defaults)

        try await store.activate(key, instanceName: "Mac")
        #expect(store.isPro)
    }

    @Test("deactivating frees the activation; offline, the license stays")
    func deactivation() async throws {
        let defaults = TemporaryDefaults()
        defer { defaults.remove() }
        let now = Date()
        let api = FakeLicenseAPI()
        let vault = MemoryVault(license(validatedDaysAgo: 1, now: now))
        let store = LicenseStore(configuration: configured, api: api, vault: vault, defaults: defaults.defaults, now: { now })
        #expect(store.isPro)

        api.deactivateReply = .failure(LicenseAPIError.unreachable)
        await #expect(throws: LicenseStore.ActivationError.unreachable) { try await store.deactivate() }
        #expect(store.isPro, "nothing is lost when the server can't be reached")

        api.deactivateReply = .success(LicenseServerReply(succeeded: true))
        try await store.deactivate()
        #expect(!store.isPro)
        #expect(vault.load() == nil)
    }

    @Test("the monthly re-check keeps Pro offline, refreshes it when valid, and ends it for a disabled key")
    func revalidation() async throws {
        let defaults = TemporaryDefaults()
        defer { defaults.remove() }
        let now = Date()
        let api = FakeLicenseAPI()

        let recent = MemoryVault(license(validatedDaysAgo: 3, now: now))
        let fresh = LicenseStore(configuration: configured, api: api, vault: recent, defaults: defaults.defaults, now: { now })
        await fresh.revalidateIfDue()
        #expect(api.calls.isEmpty, "no network request before a month has passed")

        let stale = MemoryVault(license(validatedDaysAgo: 40, now: now))
        let offline = LicenseStore(configuration: configured, api: api, vault: stale, defaults: defaults.defaults, now: { now })
        api.validateReply = .failure(LicenseAPIError.unreachable)
        await offline.revalidateIfDue()
        #expect(offline.isPro, "being offline never takes Pro away")

        api.validateReply = .success(LicenseServerReply(succeeded: true, status: "active"))
        await offline.revalidateIfDue()
        #expect(offline.isPro)
        #expect(stale.load()?.lastValidatedAt == now)

        let refunded = MemoryVault(license(validatedDaysAgo: 40, now: now))
        let disabled = LicenseStore(configuration: configured, api: api, vault: refunded, defaults: defaults.defaults, now: { now })
        api.validateReply = .success(LicenseServerReply(succeeded: false, status: "disabled"))
        await disabled.revalidateIfDue()
        #expect(!disabled.isPro)
        #expect(refunded.load() == nil)
    }

    @Test("Free gets one one-click Clean Up, remembered across launches; Pro is never limited")
    func freeOneClick() async throws {
        let defaults = TemporaryDefaults()
        defer { defaults.remove() }
        let store = LicenseStore(configuration: configured, api: FakeLicenseAPI(), vault: MemoryVault(), defaults: defaults.defaults)
        #expect(store.canUseOneClickCleanUp)

        store.consumeFreeOneClick()
        #expect(!store.canUseOneClickCleanUp)
        let relaunched = LicenseStore(configuration: configured, api: FakeLicenseAPI(), vault: MemoryVault(), defaults: defaults.defaults)
        #expect(!relaunched.canUseOneClickCleanUp)

        let pro = LicenseStore(configuration: configured, api: FakeLicenseAPI(), vault: MemoryVault(license(validatedDaysAgo: 1, now: Date())), defaults: defaults.defaults)
        #expect(pro.canUseOneClickCleanUp)
    }

    @Test("the license file round-trips and is private to the user")
    func fileVault() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let vault = FileLicenseVault(url: folder.url.appendingPathComponent("nested/license.json"))
        #expect(vault.load() == nil)
        let saved = license(validatedDaysAgo: 0, now: Date(timeIntervalSince1970: 1_800_000_000))
        vault.save(saved)
        #expect(vault.load() == saved)
        let permissions = try FileManager.default.attributesOfItem(atPath: vault.url.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
        vault.clear()
        #expect(vault.load() == nil)
    }
}

// MARK: - Lemon Squeezy replies

@Suite("Lemon Squeezy License API")
struct LemonSqueezyReplyTests {
    @Test("an activation reply is read into key status, instance and buyer")
    func activation() throws {
        let json = """
        {"activated":true,"error":null,
         "license_key":{"id":1,"status":"active","key":"38b1460a","activation_limit":3,"activation_usage":1,"created_at":"2026-09-23T00:00:00.000000Z","expires_at":null},
         "instance":{"id":"47596ad9-a811-4ebf-ac8a-03fc7b6d2a17","name":"Test","created_at":"2026-09-23T00:00:00.000000Z"},
         "meta":{"store_id":11,"order_id":2,"order_item_id":3,"product_id":22,"product_name":"BranchSpace Pro","variant_id":5,"variant_name":"Default","customer_id":6,"customer_name":"Ada","customer_email":"ada@example.com"}}
        """
        let reply = try LemonSqueezyLicenseAPI.parse(Data(json.utf8), success: "activated")
        #expect(reply == LicenseServerReply(
            succeeded: true, error: nil, status: "active", activationLimit: 3, activationUsage: 1,
            instanceID: "47596ad9-a811-4ebf-ac8a-03fc7b6d2a17", storeID: 11, productID: 22,
            customerName: "Ada", customerEmail: "ada@example.com"
        ))
    }

    @Test("an error reply keeps the server's reason")
    func error() throws {
        let reply = try LemonSqueezyLicenseAPI.parse(Data(#"{"activated":false,"error":"license_key not found.","license_key":null,"instance":null,"meta":null}"#.utf8), success: "activated")
        #expect(!reply.succeeded)
        #expect(reply.error == "license_key not found.")
        #expect(reply.instanceID == nil)
    }

    @Test("anything that isn't JSON is unreadable, not a crash")
    func garbage() {
        #expect(throws: LicenseAPIError.unreadableReply) { try LemonSqueezyLicenseAPI.parse(Data("<html>".utf8), success: "valid") }
    }

    @Test("form fields are percent-encoded")
    func formEncoding() {
        let body = String(decoding: LemonSqueezyLicenseAPI.formBody(["license_key": "A B&C", "instance_name": "Ada’s MacBook"]), as: UTF8.self)
        #expect(body == "instance_name=Ada%E2%80%99s%20MacBook&license_key=A%20B%26C")
    }
}

// MARK: - Configuration, folders, shell

@Suite("Pro plumbing")
struct ProPlumbingTests {
    @Test("store settings come from Info.plist, with a safe fallback checkout page")
    func configuration() {
        let config = LicenseConfiguration.fromBundle(Bundle(for: BundleMarker.self))
        #expect(config.checkoutURL.scheme == "https")
        #expect(!LicenseConfiguration(storeID: 0, productID: 22, checkoutURL: LicenseConfiguration.fallbackCheckoutURL).restrictsProduct)
        #expect(configured.restrictsProduct)
    }

    @Test("the login shell's PATH is read between markers, banners and all")
    func shellPath() {
        #expect(ShellEnvironment.parse("Welcome!\n__BS_PATH__/opt/homebrew/bin:/usr/bin__BS_PATH__") == "/opt/homebrew/bin:/usr/bin")
        #expect(ShellEnvironment.parse("no markers") == nil)
        let extended = ShellEnvironment.withExtras("/usr/bin")
        #expect(extended.hasPrefix("/usr/bin:"))
        #expect(extended.contains("/opt/homebrew/bin"))
        #expect(ShellEnvironment.withExtras("/opt/homebrew/bin").components(separatedBy: "/opt/homebrew/bin").count == 2, "no duplicates")
    }
}

private final class BundleMarker {}

@MainActor
@Suite("Free folder limit", .serialized)
struct FreeFolderLimitTests {
    @Test("Free scans only the first folder and keeps the others listed; Pro scans them all")
    func limit() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let rootA = try folder.child("A")
        let rootB = try folder.child("B")
        let scanned = ScannedRoots()
        let work: ScanController.ScanWork = { root, _, _ in
            scanned.append(root.lastPathComponent)
            return ScanController.ScanOutput(result: Fixtures.result(for: root, projects: ["p-\(root.lastPathComponent)"]), recommendations: [])
        }
        let controller = ScanController(rootStore: ProjectRootStore(defaults: defaults.defaults), work: work)
        controller.locationLimit = 1

        controller.selectRoots([rootA, rootB])
        #expect(await eventually { !controller.isScanning && !controller.projects.isEmpty })
        #expect(controller.locations.map(\.lastPathComponent) == ["A", "B"])
        #expect(controller.scannedLocations.map(\.lastPathComponent) == ["A"])
        #expect(scanned.values == ["A"])

        controller.locationLimit = nil
        controller.scan()
        #expect(await eventually { !controller.isScanning && controller.projects.count == 2 })
        #expect(scanned.values == ["A", "A", "B"])
    }
}

private final class ScannedRoots: @unchecked Sendable {
    private let lock = NSLock()
    private var names: [String] = []
    var values: [String] { lock.withLock { names } }
    func append(_ name: String) { lock.withLock { names.append(name) } }
}

// MARK: - Wake, for real

@MainActor
@Suite("Wake", .serialized)
struct WakeSessionTests {
    /// Whether npm is reachable through the login shell, as Wake finds it.
    nonisolated static let npmAvailable: Bool = {
        let path = ShellEnvironment.resolve()
        return path.split(separator: ":").contains { FileManager.default.isExecutableFile(atPath: "\($0)/npm") }
    }()

    @Test("Wake finds npm through the login shell and reinstalls from the lockfile", .enabled(if: npmAvailable))
    func reinstalls() async throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let project = try folder.child("app")
        try #"{ "name": "wake-fixture", "version": "1.0.0", "private": true }"#.write(to: project.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
        try #"{ "name": "wake-fixture", "version": "1.0.0", "lockfileVersion": 3, "requires": true, "packages": { "": { "name": "wake-fixture", "version": "1.0.0" } } }"#
            .write(to: project.appendingPathComponent("package-lock.json"), atomically: true, encoding: .utf8)

        let session = WakeSession(projectName: "app", plan: WakePlan(executable: "npm", arguments: ["ci", "--ignore-scripts"], workingDirectory: project, scriptsEnabled: false))
        session.start()
        #expect(await eventually(timeout: .seconds(60)) { !session.isRunning && session.state != .ready })
        #expect(session.state == .succeeded, "log: \(session.log)")
        #expect(session.log.hasPrefix("$ npm ci --ignore-scripts"))
    }

    @Test("a package manager that isn't installed fails with a plain reason")
    func missingTool() async throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let session = WakeSession(projectName: "app", plan: WakePlan(executable: "definitely-not-a-package-manager", arguments: [], workingDirectory: folder.url, scriptsEnabled: false))
        session.start()
        #expect(await eventually(timeout: .seconds(30)) { !session.isRunning && session.state != .ready })
        guard case .failed(let reason) = session.state else {
            Issue.record("expected a failure, got \(session.state)")
            return
        }
        #expect(reason.contains("isn't installed"))
    }
}

// MARK: - Trash

@Suite("Cleaned-up data in the Trash")
struct TrashedDataTests {
    private func receipt(_ id: String, bytes: UInt64, items: [(String, UInt64)]) -> CleanupReceipt {
        CleanupReceipt(
            id: id, projectID: "p-\(id)", mode: .trash, createdAt: Date(), paths: items.map(\.0), estimatedBytes: bytes,
            status: .completed, wakeCommand: nil,
            results: items.map { CandidateResult(path: "/project/\($0.0)", outcome: .trashed(trashPath: $0.0, device: 1, inode: $0.1)) }
        )
    }

    @Test("counts a cleanup while any of its folders is still in the Trash, and stops once it's emptied")
    func tally() {
        let receipts = [
            receipt("a", bytes: 2_000, items: [("/Trash/node_modules 1", 10), ("/Trash/.next 1", 11)]),
            receipt("b", bytes: 500, items: [("/Trash/dist 2", 12)]),
        ]
        #expect(TrashedData.bytesStillInTrash(receipts, isPresent: { _ in true }) == 2_500)
        #expect(TrashedData.bytesStillInTrash(receipts, isPresent: { $0.path == "/Trash/.next 1" }) == 2_000)
        #expect(TrashedData.bytesStillInTrash(receipts, isPresent: { _ in false }) == 0, "an emptied Trash holds nothing")
    }

    @Test("a reused Trash name doesn't bring back an old cleanup: only the same file counts")
    func identity() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let path = folder.url.appendingPathComponent("node_modules").path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
        var info = stat()
        #expect(lstat(path, &info) == 0)
        let same = TrashedData.Item(path: path, device: Int64(info.st_dev), inode: UInt64(info.st_ino))
        let older = TrashedData.Item(path: path, device: Int64(info.st_dev), inode: UInt64(info.st_ino) &+ 1)
        #expect(TrashedData.isPresent(same))
        #expect(!TrashedData.isPresent(older), "same name, different file: an earlier cleanup that was emptied")
        #expect(!TrashedData.isPresent(TrashedData.Item(path: path, device: nil, inode: nil)), "unconfirmed identity doesn't count")
    }
}

// MARK: - Agent worktree folders

@Suite("Agent worktree folders")
struct AgentWorktreesTests {
    private func project(at path: URL, branch: String) -> ProjectRecord {
        ProjectRecord(
            id: path.path, repositoryName: path.lastPathComponent, branchName: branch, path: path,
            packageManager: .pnpm, lastSourceActivity: Date(), state: .dormant, totalBytes: 0, reclaimableBytes: 0
        )
    }

    @Test("only agent folders that exist are detected")
    func detection() throws {
        let home = try TemporaryFolder("agent-home")
        defer { home.remove() }
        _ = try home.child(".codex/worktrees")
        _ = try home.child(".windsurf/worktrees")
        _ = try home.child(".config/superpowers/worktrees")
        try Data().write(to: home.url.appendingPathComponent(".cursor"))   // a file, not the folder

        let found = AgentWorktrees.existing(in: home.url).map { $0.path.replacingOccurrences(of: home.url.path + "/", with: "") }
        #expect(found.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/")) } == [".codex/worktrees", ".windsurf/worktrees", ".config/superpowers/worktrees"])
    }

    @Test("Codex task folders in Documents are only looked at once Documents is already scanned")
    func documentsGate() throws {
        let home = try TemporaryFolder("agent-home")
        defer { home.remove() }
        _ = try home.child("Documents/Codex")
        #expect(AgentWorktrees.existing(in: home.url).isEmpty, "no Documents permission prompt out of nowhere")
        #expect(AgentWorktrees.existing(in: home.url, documentsAllowed: true).map(\.lastPathComponent) == ["Codex"])
        #expect(AgentWorktrees.displayName(for: home.url.appendingPathComponent("Documents/Codex"), home: home.url) == "Codex tasks")
    }

    @Test("an agent folder is named after its agent; ordinary folders keep their name")
    func names() {
        let home = URL(fileURLWithPath: "/Users/ada", isDirectory: true)
        #expect(AgentWorktrees.displayName(for: home.appendingPathComponent(".codex/worktrees"), home: home) == "Codex")
        #expect(AgentWorktrees.displayName(for: home.appendingPathComponent(".config/superpowers/worktrees"), home: home) == "Superpowers")
        #expect(AgentWorktrees.displayName(for: home.appendingPathComponent("Developer"), home: home) == "Developer")
        #expect(AgentWorktrees.agent(for: home.appendingPathComponent(".codex/worktrees/6362/app"), home: home)?.agent == "Codex")
        #expect(AgentWorktrees.agent(for: home.appendingPathComponent(".codex-backup/worktrees"), home: home) == nil, "no prefix matches")
    }

    @Test("a detached HEAD says which agent run it is, instead of \"HEAD\"")
    func branchLabels() {
        let home = URL(fileURLWithPath: "/Users/ada", isDirectory: true)
        let run = project(at: home.appendingPathComponent(".codex/worktrees/6362/webxify-whatsapp-platform"), branch: "HEAD")
        #expect(AgentWorktrees.branchLabel(for: run, home: home) == "Codex · 6362")
        let elsewhere = project(at: home.appendingPathComponent("Developer/app"), branch: "HEAD")
        #expect(AgentWorktrees.branchLabel(for: elsewhere, home: home) == "Detached HEAD")
        let named = project(at: home.appendingPathComponent(".windsurf/worktrees/x/y"), branch: "cascade/fix")
        #expect(AgentWorktrees.branchLabel(for: named, home: home) == "cascade/fix")
    }
}

// MARK: - Emptying BranchSpace's items from the Trash

@Suite("Emptying BranchSpace's items from the Trash")
struct EmptyTrashTests {
    private func receipt(_ id: String, bytes: UInt64, items: [(String, UInt64)]) -> CleanupReceipt {
        CleanupReceipt(
            id: id, projectID: "p-\(id)", mode: .trash, createdAt: Date(), paths: items.map(\.0), estimatedBytes: bytes,
            status: .completed, wakeCommand: nil,
            results: items.map { CandidateResult(path: "/project/\($0.0)", outcome: .trashed(trashPath: $0.0, device: 1, inode: $0.1)) }
        )
    }

    @Test("deletes only items that are still the same file, and reports what was freed")
    func emptiesPresentItems() {
        let receipts = [
            receipt("a", bytes: 2_000, items: [("/Trash/node_modules", 10), ("/Trash/.next", 11)]),
            receipt("b", bytes: 500, items: [("/Trash/dist", 12)]),       // already emptied by the user
        ]
        var deleted: [String] = []
        let outcome = TrashedData.empty(receipts, isPresent: { $0.inode == 10 || $0.inode == 11 }, remove: { deleted.append($0.path) })
        #expect(deleted == ["/Trash/node_modules", "/Trash/.next"])
        #expect(outcome.emptiedReceiptIDs == ["a"])
        #expect(outcome.freedBytes == 2_000)
        #expect(outcome.failures.isEmpty)
    }

    @Test("a same-named item that isn't the original is never deleted")
    func identityProtects() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let path = folder.url.appendingPathComponent("node_modules").path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
        var info = stat()
        _ = lstat(path, &info)
        let stale = receipt("old", bytes: 1_000, items: [(path, UInt64(info.st_ino) &+ 7)])

        let outcome = TrashedData.empty([stale], remove: { try FileManager.default.removeItem(at: $0) })
        #expect(FileManager.default.fileExists(atPath: path), "a newer folder that reused the name stays")
        #expect(outcome.emptiedReceiptIDs.isEmpty)
        #expect(outcome.freedBytes == 0)
    }

    @Test("a deletion that fails keeps the receipt open")
    func failureKeepsReceipt() {
        struct Denied: Error {}
        let outcome = TrashedData.empty([receipt("a", bytes: 100, items: [("/Trash/x", 1)])], isPresent: { _ in true }, remove: { _ in throw Denied() })
        #expect(outcome.emptiedReceiptIDs.isEmpty)
        #expect(outcome.failures == ["/Trash/x"])
        #expect(outcome.freedBytes == 0)
    }
}

// MARK: - Developer Data map

@MainActor
@Suite("Developer Data map", .serialized)
struct DeveloperDataMapTests {
    @Test("what can be cleaned counts only cleanable targets, and is what the default selection frees")
    func totalsAgree() async throws {
        let home = try TemporaryFolder("devdata-map")
        defer { home.remove() }
        for (path, size) in [(".cache/uv/a.bin", 300_000), (".gemini/profile.bin", 900_000), ("Library/Caches/ms-playwright/chromium-1/b.bin", 200_000)] {
            let file = home.url.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            var bytes = [UInt8](repeating: 0, count: size)
            for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255) }
            try Data(bytes).write(to: file)
        }
        let memory = SystemMemorySnapshot(swapUsedBytes: 0, swapFileBytes: 0, swapFileCount: 0, sleepImageBytes: 0, physicalMemoryBytes: 1, pressure: .normal, topApps: [])
        let controller = DeveloperDataController(scanner: DevDataScanner(home: home.url, environment: [:]), memoryReader: { memory })

        controller.refresh()
        #expect(await eventually(timeout: .seconds(10)) { !controller.isScanning && controller.measurements.count == 3 })

        let gemini = try #require(controller.measurements.first { $0.id == "gemini" })
        #expect(controller.totalOnDiskBytes >= gemini.onDiskBytes + 500_000, "the total includes everything found")
        #expect(controller.cleanableBytes == DevDataSelection.bytes(controller.cleanSelection, in: controller.measurements), "Clean frees the headline")
        #expect(!controller.cleanSelection.contains("gemini"), "your settings and history are never selected")
        #expect(controller.sections.map(\.category) == [.packageCaches, .testBrowsers, .agentData], "catalog order")
    }
}
