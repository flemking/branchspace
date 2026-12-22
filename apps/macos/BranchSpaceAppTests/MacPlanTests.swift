import Foundation
import Testing
@testable import BranchSpaceApp
import DeveloperData

@Suite("My Mac plan")
struct MacPlanTests {
    let home = URL(fileURLWithPath: "/Users/test", isDirectory: true)
    let now = Date(timeIntervalSince1970: 2_000_000_000)

    private func find(_ path: String, _ gigabytes: Double, rule: String = "node_modules") -> GeneratedFolderFind {
        GeneratedFolderFind(path: "/Users/test/" + path, ruleName: rule, bytes: UInt64(gigabytes * 1_000_000_000), lastModified: nil)
    }

    private func map(_ finds: [GeneratedFolderFind], children: [DiskMapNode] = []) -> DiskMap {
        DiskMap(roots: [DiskMapNode(path: home.path, name: "test", bytes: 400_000_000_000, children: children)],
                generated: finds, unreadableCount: 0, fileCount: 1, scannedAt: now, duration: 1)
    }

    @Test("rebuildable folders outside the scanned folders become one row that scans their folders")
    func outside() throws {
        let finds = [
            find("Documents/GitHub/a/node_modules", 3),
            find("Documents/GitHub/b/node_modules", 2),
            find("Development/wpulse/node_modules", 1),
            find("Development/other/node_modules", 1),
            find("Projects/scanned/node_modules", 5)
        ]
        let plan = MacCleanupPlanner.plan(MacPlanInputs(map: map(finds), locations: [home.appendingPathComponent("Projects")], home: home, now: now))
        let row = try #require(plan.items.first { $0.id == "projects-outside" })
        #expect(row.tier == .safe)
        #expect(row.bytes == 7_000_000_000, "the scanned folder's project isn't counted again")
        guard case .addLocations(let urls) = row.action else { Issue.record("should scan folders"); return }
        // Documents is never scanned whole; Development's projects collapse into it.
        #expect(Set(urls.map(\.path)) == ["/Users/test/Documents/GitHub", "/Users/test/Development"])
    }

    @Test("running apps, recently used apps and small apps are never suggested")
    func apps() {
        func app(_ name: String, gigabytes: Double, daysAgo: Double?) -> InstalledApp {
            InstalledApp(url: URL(fileURLWithPath: "/Applications/\(name).app"), name: name, bundleID: "com.example.\(name)", version: nil,
                         bundleBytes: UInt64(gigabytes * 1_000_000_000), dataLocations: [], isApple: false, isAppStore: false,
                         lastUsed: daysAgo.map { now.addingTimeInterval(-$0 * 86_400) }, lastUsedIsEstimate: false)
        }
        let inventory = AppInventory(apps: [
            app("Old", gigabytes: 2, daysAgo: 200),
            app("Fresh", gigabytes: 2, daysAgo: 3),
            app("Month", gigabytes: 2, daysAgo: 45),
            app("Tiny", gigabytes: 0.05, daysAgo: 300),
            app("Open", gigabytes: 2, daysAgo: 300),
            app("Unknown", gigabytes: 1, daysAgo: nil)
        ], leftovers: [], installers: [], scannedAt: now)
        let plan = MacCleanupPlanner.plan(MacPlanInputs(inventory: inventory, runningApps: ["/Applications/Open.app"], home: home, now: now))
        #expect(Set(plan.items(in: .apps).map(\.title)) == ["Old", "Month", "Unknown"])
    }

    @Test("the Trash and big unexplained folders are pointed out, net of what other rows count")
    func folders() {
        let trash = DiskMapNode(path: "/Users/test/.Trash", name: ".Trash", bytes: 3_000_000_000)
        let downloads = DiskMapNode(path: "/Users/test/Downloads", name: "Downloads", bytes: 8_000_000_000)
        let docs = DiskMapNode(path: "/Users/test/Documents", name: "Documents", bytes: 6_000_000_000)
        let plan = MacCleanupPlanner.plan(MacPlanInputs(
            map: map([find("Documents/GitHub/a/node_modules", 5)], children: [trash, downloads, docs]), home: home, now: now))
        #expect(plan.items.contains { $0.id == "trash" && $0.tier == .safe && $0.bytes == 3_000_000_000 })
        #expect(plan.items.contains { $0.id == "folder-/Users/test/Downloads" && $0.tier == .review })
        #expect(!plan.items.contains { $0.id == "folder-/Users/test/Documents" }, "5 of its 6 GB are rebuildable folders")
    }

    @Test("the breakdown counts each byte once and leaves the rest to macOS")
    func breakdown() {
        let homeNode = DiskMapNode(path: home.path, name: "test", bytes: 100, children: [
            DiskMapNode(path: "/Users/test/Library", name: "Library", bytes: 40),
            DiskMapNode(path: "/Users/test/Music", name: "Music", bytes: 10)
        ])
        let apps = DiskMapNode(path: "/Applications", name: "Applications", bytes: 20)
        let map = DiskMap(roots: [homeNode, apps], generated: [GeneratedFolderFind(path: "/Users/test/p/node_modules", ruleName: "node_modules", bytes: 15, lastModified: nil)],
                          unreadableCount: 0, fileCount: 1, scannedAt: now, duration: 1)
        let breakdown = DiskBreakdown.make(map: map, measurements: [], usedBytes: 200, home: home)
        #expect(breakdown.bytes(of: .rebuildable) == 15)
        #expect(breakdown.bytes(of: .appData) == 40)
        #expect(breakdown.bytes(of: .media) == 10)
        #expect(breakdown.bytes(of: .documents) == 35)
        #expect(breakdown.bytes(of: .apps) == 20)
        #expect(breakdown.bytes(of: .other) == 80)
        #expect(breakdown.parts.reduce(0) { $0 + $1.bytes } == 200)
    }

    @Test("Clean Up selects only what rebuilds by itself; apps can be added, information can't")
    func oneClick() {
        let inventory = AppInventory(apps: [], leftovers: [AppLeftover(url: URL(fileURLWithPath: "/Users/test/Library/Application Support/Gone"),
                                                                       kind: "Application Support", bytes: 2_000_000_000, lastModified: nil)],
                                     installers: [], scannedAt: now)
        let trash = DiskMapNode(path: "/Users/test/.Trash", name: ".Trash", bytes: 3_000_000_000)
        let plan = MacCleanupPlanner.plan(MacPlanInputs(map: map([find("Documents/GitHub/a/node_modules", 5)], children: [trash]),
                                                        inventory: inventory, home: home, now: now))
        #expect(plan.defaultSelection.isEmpty, "the Trash and folders outside the scan only open screens")
        let leftovers = plan.items.first { $0.id == "apps-leftovers" }
        #expect(leftovers?.runsInOneClick == true)
        #expect(leftovers?.isSelectedByDefault == false)
        #expect(plan.selectedBytes(["apps-leftovers", "trash", "projects-outside"]) == 2_000_000_000)
    }

    @Test("the figure counts only what Clean Up is sure to free, and the plan says why the rest is left out")
    func honestFigure() throws {
        func measured(_ id: String, _ gigabytes: Double, keeps: Double? = nil) throws -> DevDataMeasurement {
            let bytes = UInt64(gigabytes * 1_000_000_000)
            return DevDataMeasurement(target: try #require(DevDataCatalog.target(id: id)), locations: [home], onDiskBytes: bytes, freeableBytes: bytes,
                                      isPartial: false, measuredAt: now, keepInUseBytes: keeps.map { UInt64($0 * 1_000_000_000) })
        }
        let trash = DiskMapNode(path: "/Users/test/.Trash", name: ".Trash", bytes: 3_000_000_000)
        let plan = MacCleanupPlanner.plan(MacPlanInputs(
            map: map([], children: [trash]),
            measurements: [try measured("npm", 9), try measured("go", 4, keeps: 1), try measured("yarn", 2),
                           try measured("chrome-cache", 5), try measured("npx", 3)],
            inUse: ["chrome-cache": TargetInUse(name: "Google Chrome", canQuit: true)], home: home, now: now))

        let selection = plan.defaultSelection
        #expect(selection == ["devdata-npm", "devdata-go", "devdata-yarn", "devdata-npx"], "an open app's cache is left out, not tried and skipped")
        #expect(plan.selectedBytes(selection) == 6_000_000_000, "Go's build cache, Yarn and npx; npm's prune only has an \"up to\"")
        #expect(plan.selectedTrashBytes(selection) == 3_000_000_000)
        #expect(plan.items.first { $0.id == "devdata-chrome-cache" }?.runsInOneClick == false)
        let why = plan.notCounted.joined(separator: "\n")
        #expect(why.contains("Google Chrome isn't running"))
        #expect(why.contains("Up to 9 GB in npm"))
        #expect(why.contains("3 GB already in the Trash"))
        #expect(MacPlan.figure(plan.selectedItems(["devdata-npm"])) == "Up to 9 GB", "a ticked row never reads as nothing selected")
        #expect(MacPlan.figure(plan.selectedItems(selection)) == "6 GB")
        #expect(MacPlan.figure([]) == nil)
    }
}
