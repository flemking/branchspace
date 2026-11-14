import Foundation

/// A place an app keeps data in your Library, found by its bundle identifier or name.
public struct AppDataLocation: Identifiable, Equatable, Sendable {
    public var id: String { url.path }
    public let url: URL
    /// "Application Support", "Caches", "Container"…
    public let kind: String
    public let bytes: UInt64

    public init(url: URL, kind: String, bytes: UInt64) {
        self.url = url
        self.kind = kind
        self.bytes = bytes
    }
}

/// An installed app, with everything it keeps elsewhere.
public struct InstalledApp: Identifiable, Equatable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let name: String
    public let bundleID: String?
    public let version: String?
    public let bundleBytes: UInt64
    public let dataLocations: [AppDataLocation]
    /// Made by Apple (`com.apple.*`).
    public let isApple: Bool
    /// Installed from the Mac App Store.
    public let isAppStore: Bool
    /// When it was last opened, as macOS records it, or else when its data last changed.
    public let lastUsed: Date?
    /// True when `lastUsed` comes from its data changing rather than from macOS's record of opening it.
    public let lastUsedIsEstimate: Bool

    public init(url: URL, name: String, bundleID: String?, version: String?, bundleBytes: UInt64, dataLocations: [AppDataLocation],
                isApple: Bool, isAppStore: Bool, lastUsed: Date?, lastUsedIsEstimate: Bool) {
        self.url = url
        self.name = name
        self.bundleID = bundleID
        self.version = version
        self.bundleBytes = bundleBytes
        self.dataLocations = dataLocations
        self.isApple = isApple
        self.isAppStore = isAppStore
        self.lastUsed = lastUsed
        self.lastUsedIsEstimate = lastUsedIsEstimate
    }

    public var dataBytes: UInt64 { dataLocations.reduce(0) { $0 + $1.bytes } }
    public var totalBytes: UInt64 { bundleBytes + dataBytes }

    /// Days since it was last used, or nil when unknown.
    public func idleDays(now: Date = Date()) -> Int? {
        lastUsed.map { max(0, Int(now.timeIntervalSince($0) / 86_400)) }
    }
}

/// A folder in your Library that no installed app claims: usually left behind by an app you deleted.
public struct AppLeftover: Identifiable, Equatable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let kind: String
    public let bytes: UInt64
    public let lastModified: Date?

    public init(url: URL, kind: String, bytes: UInt64, lastModified: Date?) {
        self.url = url
        self.kind = kind
        self.bytes = bytes
        self.lastModified = lastModified
    }

    public var name: String { url.lastPathComponent }
}

/// An installer sitting in Downloads (.dmg, .pkg) — once the app is installed, it's only taking space.
public struct DownloadedInstaller: Identifiable, Equatable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let bytes: UInt64
    public let downloadedAt: Date?

    public init(url: URL, bytes: UInt64, downloadedAt: Date?) {
        self.url = url
        self.bytes = bytes
        self.downloadedAt = downloadedAt
    }
}

public struct AppInventory: Equatable, Sendable {
    public let apps: [InstalledApp]
    public let leftovers: [AppLeftover]
    public let installers: [DownloadedInstaller]
    public let scannedAt: Date

    public init(apps: [InstalledApp], leftovers: [AppLeftover], installers: [DownloadedInstaller], scannedAt: Date) {
        self.apps = apps
        self.leftovers = leftovers
        self.installers = installers
        self.scannedAt = scannedAt
    }

    public var appBytes: UInt64 { apps.reduce(0) { $0 + $1.totalBytes } }
    public var leftoverBytes: UInt64 { leftovers.reduce(0) { $0 + $1.bytes } }
    public var installerBytes: UInt64 { installers.reduce(0) { $0 + $1.bytes } }
}

/// Lists installed apps with their size and the data they keep in your Library, finds Library folders no installed app
/// claims, and installers left in Downloads. Read-only.
public struct AppInventoryScanner: Sendable {
    public let home: URL
    public let applicationFolders: [URL]
    /// Leftover folders smaller than this aren't worth listing.
    public let minimumLeftoverBytes: UInt64
    public let measure: @Sendable (URL) -> UInt64
    public let lastOpened: @Sendable (URL) -> Date?
    /// Folders not read without Full Disk Access (other apps' containers, Downloads): their size shows as unknown.
    public let protected: Set<String>

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        applicationFolders: [URL]? = nil,
        minimumLeftoverBytes: UInt64 = 50_000_000,
        measure: @escaping @Sendable (URL) -> UInt64 = { DiskMapScanner.allocatedBytes(of: $0) },
        lastOpened: @escaping @Sendable (URL) -> Date? = AppInventoryScanner.spotlightLastUsed,
        protected: Set<String> = DiskMapScanner.privacyProtectedPaths()
    ) {
        self.home = home
        self.applicationFolders = applicationFolders ?? [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")]
        self.minimumLeftoverBytes = minimumLeftoverBytes
        self.measure = measure
        self.lastOpened = lastOpened
        self.protected = protected
    }

    /// Whether reading inside `url` could make macOS ask for permission.
    func isProtected(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return protected.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// The size of `url`, or 0 without reading it when it's protected.
    func size(_ url: URL) -> UInt64 { isProtected(url) ? 0 : measure(url) }

    /// Where apps keep data, relative to ~/Library, and what to call each.
    static let libraryLocations: [(path: String, kind: String)] = [
        ("Application Support", "Application Support"),
        ("Caches", "Caches"),
        ("Containers", "Container"),
        ("Group Containers", "Group Container"),
        ("Logs", "Logs"),
        ("HTTPStorages", "HTTP Storage"),
        ("WebKit", "WebKit"),
        ("Saved Application State", "Saved State"),
        ("Preferences", "Preferences"),
        ("Application Scripts", "Scripts")
    ]

    /// Library folders macOS and its frameworks own; never called leftovers.
    static let systemNames: Set<String> = [
        "addressbook", "callhistorydb", "callhistorytransactions", "clouddocs", "cloudkit", "crashreporter", "dock", "familycircle",
        "fileprovider", "icdd", "knowledge", "mobilesync", "networkserviceproxy", "syncservices", "accounts", "animoji",
        "contextstoreagent", "dmd", "identityservices", "tipsd", "geoservices", "homeenergyd", "metadata", "applepushservice",
        "askpermission", "photos", "quick look", "spotlight", "sharedfilelist", "siri", "audiocomponents", "voicetrigger",
        "default.store", "networkingextension", "videosubscriptionsd", "transparency", "familysettings", "ubiquity",
        "persona", "mailservicesagent", "assistant", "fontcollections", "keyboardservices", "ckpersistence", "abs",
        "cachedata", "sentry", "crashpad", "google", "microsoft", "mozilla", "jetbrains", "adobe", "pip", "node-gyp", "yarn",
        "homebrew", "ms-playwright", "cocoapods", "org.swift.swiftpm", "go-build", "typescript", "pnpm", "bun", "deno", "uv",
        "claude-cli-nodejs", "electron", "squirrel", "sparkle", "shipit", "com.crashlytics", "segment", "firebase", "fsevents"
    ]

    public func scan(isCancelled: @Sendable () -> Bool = { false }) -> AppInventory {
        var apps: [InstalledApp] = []
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let entries = Self.libraryLocations.map { location in
            (location.kind, library.appendingPathComponent(location.path, isDirectory: true),
             (try? FileManager.default.contentsOfDirectory(atPath: library.appendingPathComponent(location.path).path)) ?? [])
        }
        var claimed = Set<String>()

        for bundle in appBundles() {
            if isCancelled() { break }
            let info = Bundle(url: bundle)?.infoDictionary ?? [:]
            let bundleID = info["CFBundleIdentifier"] as? String
            let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? bundle.deletingPathExtension().lastPathComponent
            let fileName = bundle.deletingPathExtension().lastPathComponent
            let apple = bundleID?.hasPrefix("com.apple.") ?? false
            var data: [AppDataLocation] = []
            for (kind, folder, names) in entries {
                for entry in names where Self.belongs(entry: entry, bundleID: bundleID, names: [name, fileName]) {
                    // macOS's and shared vendor folders (com.apple.*, Google, JetBrains…) never go with one app, except
                    // an Apple app's folders named by its own identifier.
                    if Self.isSystem(entry), !(apple && Self.belongs(entry: entry, bundleID: bundleID, names: [])) { continue }
                    let url = folder.appendingPathComponent(entry)
                    guard !claimed.contains(url.path) else { continue }
                    claimed.insert(url.path)
                    data.append(AppDataLocation(url: url, kind: kind, bytes: size(url)))
                }
            }
            let opened = lastOpened(bundle)
            // Preferences are rewritten by macOS itself now and then, so they don't say when the app was used.
            let estimate = opened == nil ? data.filter { $0.kind != "Preferences" && !isProtected($0.url) }.compactMap { Self.modified($0.url) }.max() : nil
            apps.append(InstalledApp(
                url: bundle, name: name, bundleID: bundleID, version: info["CFBundleShortVersionString"] as? String,
                bundleBytes: measure(bundle), dataLocations: data.sorted { $0.bytes > $1.bytes },
                isApple: apple,
                isAppStore: FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Contents/_MASReceipt").path),
                lastUsed: opened ?? estimate, lastUsedIsEstimate: opened == nil && estimate != nil
            ))
        }

        // Leftovers: big folders where apps keep data that no installed app claims.
        var leftovers: [AppLeftover] = []
        for (kind, folder, names) in entries where ["Application Support", "Container", "Group Container", "Caches"].contains(kind) {
            for entry in names where !entry.hasPrefix(".") {
                if isCancelled() { break }
                let url = folder.appendingPathComponent(entry)
                guard !claimed.contains(url.path), !Self.isSystem(entry), !isProtected(url) else { continue }
                // Claimed by an app under another spelling (helpers, vendors): leave it.
                if apps.contains(where: { Self.belongs(entry: entry, bundleID: $0.bundleID, names: [$0.name], loose: true) }) { continue }
                let bytes = measure(url)
                guard bytes >= minimumLeftoverBytes else { continue }
                leftovers.append(AppLeftover(url: url, kind: kind, bytes: bytes, lastModified: Self.modified(url)))
            }
        }

        return AppInventory(
            apps: apps.sorted { $0.totalBytes > $1.totalBytes },
            leftovers: leftovers.sorted { $0.bytes > $1.bytes },
            installers: installers(),
            scannedAt: Date()
        )
    }

    /// `.app` bundles in the Applications folders and one level of sub-folders (Utilities, vendor folders).
    func appBundles() -> [URL] {
        var bundles: [URL] = []
        for folder in applicationFolders {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            for name in names where !name.hasPrefix(".") {
                let url = folder.appendingPathComponent(name)
                if name.hasSuffix(".app") {
                    bundles.append(url)
                } else if DevDataTarget.isDirectory(url) {
                    let inner = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
                    bundles += inner.filter { $0.hasSuffix(".app") }.map { url.appendingPathComponent($0) }
                }
            }
        }
        return bundles
    }

    /// Installers directly inside Downloads. Downloads is private: when BranchSpace can't read it, nothing is listed.
    func installers() -> [DownloadedInstaller] {
        let downloads = home.appendingPathComponent("Downloads", isDirectory: true)
        guard !isProtected(downloads) else { return [] }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: downloads.path)) ?? []
        return names
            .filter { ["dmg", "pkg", "mpkg", "xip"].contains(($0 as NSString).pathExtension.lowercased()) }
            .map { downloads.appendingPathComponent($0) }
            .map { DownloadedInstaller(url: $0, bytes: measure($0), downloadedAt: Self.modified($0)) }
            .filter { $0.bytes > 0 }
            .sorted { $0.bytes > $1.bytes }
    }

    // MARK: - Matching

    static func normalized(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    /// Whether a Library entry belongs to an app. Strict matching uses the bundle identifier (exactly, as a prefix
    /// `id.something`, or inside a group container name) or the app's name. Loose matching also accepts the vendor
    /// part of the identifier (`com.google.Chrome` → "Google"), for deciding what is *not* a leftover.
    static func belongs(entry: String, bundleID: String?, names: [String], loose: Bool = false) -> Bool {
        let base = (entry as NSString).pathExtension == "plist" || entry.hasSuffix(".savedState")
            ? ((entry as NSString).deletingPathExtension)
            : entry
        let lowered = base.lowercased()
        if let bundleID = bundleID?.lowercased(), !bundleID.isEmpty {
            // The identifier comes from the app's own Info.plist. A short one ("com", "com.google") would claim a whole
            // vendor's or macOS's folders, so it needs two parts to match at all and three to claim `id.something`.
            let parts = bundleID.split(separator: ".", omittingEmptySubsequences: false)
            if parts.count >= 2, !parts.contains(where: \.isEmpty) {
                if lowered == bundleID || lowered.hasSuffix("." + bundleID) { return true }
                if parts.count >= 3, lowered.hasPrefix(bundleID + ".") { return true }
            }
            if loose {
                let parts = bundleID.split(separator: ".").map(String.init).filter { $0.count >= 4 && !["com", "org", "net", "app", "mac", "macos", "desktop"].contains($0) }
                let entryKey = normalized(base)
                if parts.contains(where: { normalized($0) == entryKey }) { return true }
            }
        }
        let key = normalized(base)
        guard key.count >= 3 else { return false }
        return names.contains { normalized($0) == key }
    }

    static func isSystem(_ entry: String) -> Bool {
        let lowered = entry.lowercased()
        return lowered.hasPrefix("com.apple.") || lowered.hasPrefix("group.com.apple.") || lowered.hasPrefix("apple")
            || lowered.contains(".apple.") || systemNames.contains(lowered)
    }

    static func modified(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// When macOS last opened the app (Spotlight's record). Nil when Spotlight doesn't index it.
    public static let spotlightLastUsed: @Sendable (URL) -> Date? = { url in
        NSMetadataItem(url: url)?.value(forAttribute: "kMDItemLastUsedDate") as? Date
    }
}
