import Foundation
import Testing
@testable import DeveloperData

@Suite("Disk map")
struct DiskMapTests {
    private func makeTree() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("diskmap-\(UUID().uuidString)", isDirectory: true)
        let fm = FileManager.default
        func write(_ path: String, bytes: Int) throws {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 7, count: bytes).write(to: url)
        }
        try write("Projects/web/package.json", bytes: 10)
        try write("Projects/web/src/index.ts", bytes: 10)
        try write("Projects/web/node_modules/react/index.js", bytes: 300_000)
        try write("Projects/web/node_modules/react/node_modules/x/index.js", bytes: 100_000)
        try write("Projects/app/src-tauri/Cargo.toml", bytes: 10)
        try write("Projects/app/src-tauri/target/debug/app", bytes: 500_000)
        // A `target` without Cargo.toml is somebody's own folder.
        try write("Projects/notes/target/plan.md", bytes: 200_000)
        // `node_modules` with no project beside it (a global install) isn't a project's.
        try write("tools/lib/node_modules/cli/index.js", bytes: 200_000)
        try write("Music/song.m4a", bytes: 400_000)
        return root
    }

    @Test("sizes add up and the largest folders are kept, biggest first")
    func sizes() async throws {
        let root = try makeTree()
        defer { try? FileManager.default.removeItem(at: root) }
        let map = try await DiskMapScanner(roots: [root], depth: 2, minimumNodeBytes: 1, minimumGeneratedBytes: 1, generatedExclusions: []).scan()
        let top = try #require(map.roots.first)
        #expect(top.bytes >= 1_700_000)
        #expect(top.children.first?.name == "Projects")
        #expect(top.children.map(\.name).contains("Music"))
        #expect(map.node(at: root.appendingPathComponent("Projects/web").standardizedFileURL.path) != nil)
    }

    @Test("rebuildable folders are found next to their project file, once, and not inside each other")
    func generated() async throws {
        let root = try makeTree()
        defer { try? FileManager.default.removeItem(at: root) }
        let map = try await DiskMapScanner(roots: [root], depth: 2, minimumNodeBytes: 1, minimumGeneratedBytes: 1, generatedExclusions: []).scan()
        let names = Set(map.generated.map { ($0.path as NSString).lastPathComponent + "@" + (($0.projectPath as NSString).lastPathComponent) })
        #expect(names == ["node_modules@web", "target@src-tauri"])
        let modules = try #require(map.generated.first { $0.ruleName == "node_modules" })
        #expect(modules.bytes >= 400_000)
    }

    @Test("excluded folders are measured but never searched for project folders")
    func exclusions() async throws {
        let root = try makeTree()
        defer { try? FileManager.default.removeItem(at: root) }
        let excluded = root.appendingPathComponent("Projects").standardizedFileURL.path
        let map = try await DiskMapScanner(roots: [root], depth: 1, minimumNodeBytes: 1, minimumGeneratedBytes: 1, generatedExclusions: [excluded]).scan()
        #expect(map.generated.isEmpty)
        #expect(map.roots.first?.bytes ?? 0 >= 1_700_000)
    }

    @Test("privacy-protected folders are never entered, and are listed as skipped")
    func skipping() async throws {
        let root = try makeTree()
        defer { try? FileManager.default.removeItem(at: root) }
        let music = root.appendingPathComponent("Music").standardizedFileURL.path
        let map = try await DiskMapScanner(roots: [root], depth: 1, minimumNodeBytes: 1, minimumGeneratedBytes: 1, generatedExclusions: [],
                                           skipping: [music]).scan()
        #expect(map.skipped == [music])
        #expect(map.node(at: music) == nil)
    }

    @Test("without Full Disk Access, protected folders are skipped unless a scanned folder is inside them")
    func protectedPaths() {
        let home = URL(fileURLWithPath: "/Users/test")
        let paths = DiskMapScanner.privacyProtectedPaths(home: home, allowed: [home.appendingPathComponent("Documents/GitHub")], hasFullDiskAccess: false)
        #expect(paths.contains("/Users/test/Music"))
        #expect(paths.contains("/Users/test/Library/Containers"))
        #expect(!paths.contains("/Users/test/Documents"))
        #expect(DiskMapScanner.privacyProtectedPaths(home: home, hasFullDiskAccess: true).isEmpty)
        let wholeMac = DiskMapScanner.privacyProtectedPaths(home: home, allowed: [home], hasFullDiskAccess: false)
        #expect(!wholeMac.contains(home.appendingPathComponent("Documents").path))
        #expect(wholeMac.contains(home.appendingPathComponent("Library/Messages").path))
    }
}

@Suite("App inventory")
struct AppInventoryTests {
    @Test("Library folders match an app by bundle identifier or name")
    func matching() {
        #expect(AppInventoryScanner.belongs(entry: "com.tinyspeck.slackmacgap", bundleID: "com.tinyspeck.slackmacgap", names: ["Slack"]))
        #expect(AppInventoryScanner.belongs(entry: "com.tinyspeck.slackmacgap.ShipIt", bundleID: "com.tinyspeck.slackmacgap", names: ["Slack"]))
        #expect(AppInventoryScanner.belongs(entry: "com.tinyspeck.slackmacgap.plist", bundleID: "com.tinyspeck.slackmacgap", names: ["Slack"]))
        #expect(AppInventoryScanner.belongs(entry: "Slack", bundleID: "com.tinyspeck.slackmacgap", names: ["Slack"]))
        #expect(AppInventoryScanner.belongs(entry: "group.com.docker", bundleID: "com.docker", names: ["Docker"]))
        #expect(!AppInventoryScanner.belongs(entry: "Code", bundleID: "com.todesktop.230313mzl4w4u92", names: ["Cursor"]))
        // Loose matching: a vendor folder counts as the app's, so it's never called a leftover.
        #expect(AppInventoryScanner.belongs(entry: "Citro Labs", bundleID: "com.citrolabs.ego", names: ["ego lite"], loose: true))
        #expect(!AppInventoryScanner.belongs(entry: "Citro Labs", bundleID: "com.citrolabs.ego", names: ["ego lite"]))
    }

    @Test("a short bundle identifier or a vendor name doesn't claim other apps' folders")
    func shortIdentifiers() throws {
        #expect(!AppInventoryScanner.belongs(entry: "com.apple.Safari.plist", bundleID: "com", names: ["X"]))
        #expect(!AppInventoryScanner.belongs(entry: "com.google.Chrome", bundleID: "com.google", names: ["X"]))
        #expect(!AppInventoryScanner.belongs(entry: "com.other.app", bundleID: "com..", names: ["X"]))

        // An app whose Info.plist says "com" and whose name is "Google" claims nothing of anyone else's.
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("apps-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let fm = FileManager.default
        let app = home.appendingPathComponent("Applications/Google.app/Contents")
        try fm.createDirectory(at: app, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": "com", "CFBundleName": "Google"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: app.appendingPathComponent("Info.plist"))
        for path in ["Library/Preferences/com.apple.dock.plist", "Library/Preferences/com.other.app.plist",
                     "Library/Application Support/com.other.app/a", "Library/Application Support/Google/Chrome/b"] {
            let url = home.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 1, count: 16).write(to: url)
        }
        let inventory = AppInventoryScanner(home: home, applicationFolders: [home.appendingPathComponent("Applications")],
                                            lastOpened: { _ in nil }, protected: []).scan()
        #expect(try #require(inventory.apps.first).dataLocations.isEmpty)
    }

    @Test("macOS's own folders are never leftovers")
    func system() {
        #expect(AppInventoryScanner.isSystem("com.apple.Safari"))
        #expect(AppInventoryScanner.isSystem("CloudDocs"))
        #expect(!AppInventoryScanner.isSystem("Windsurf"))
    }

    @Test("apps, their data, leftovers and installers are found in a home folder")
    func scan() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("apps-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let fm = FileManager.default
        let app = home.appendingPathComponent("Applications/Demo.app/Contents")
        try fm.createDirectory(at: app, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": "com.example.demo", "CFBundleName": "Demo"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: app.appendingPathComponent("Info.plist"))
        for path in ["Library/Application Support/Demo/a", "Library/Caches/com.example.demo/b", "Library/Application Support/Windsurf/c", "Downloads/Demo.dmg"] {
            let url = home.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 1, count: 4096).write(to: url)
        }
        let inventory = AppInventoryScanner(home: home, applicationFolders: [home.appendingPathComponent("Applications")],
                                            minimumLeftoverBytes: 1, lastOpened: { _ in nil }, protected: []).scan()
        let demo = try #require(inventory.apps.first)
        #expect(demo.name == "Demo")
        #expect(Set(demo.dataLocations.map(\.kind)) == ["Application Support", "Caches"])
        #expect(demo.lastUsedIsEstimate)
        #expect(inventory.leftovers.map(\.name) == ["Windsurf"])
        #expect(inventory.installers.map { $0.url.lastPathComponent } == ["Demo.dmg"])
    }
}
