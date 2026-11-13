import Foundation
import Testing
@testable import BranchSpaceApp
import BranchSpaceModels
import DeveloperData

@Suite("My Mac map")
struct MacMapTests {
    let home = URL(fileURLWithPath: "/Users/test", isDirectory: true)
    let gb: UInt64 = 1_000_000_000

    private func node(_ name: String, _ gigabytes: UInt64, children: [DiskMapNode] = []) -> DiskMapNode {
        DiskMapNode(path: home.path + "/" + name, name: name, bytes: gigabytes * gb, children: children)
    }

    private func map(_ children: [DiskMapNode], generated: [GeneratedFolderFind] = []) -> DiskMap {
        DiskMap(roots: [DiskMapNode(path: home.path, name: "test", bytes: 500 * gb, children: children)],
                generated: generated, unreadableCount: 0, fileCount: 1, scannedAt: Date(), duration: 1)
    }

    @Test("builds are grouped by kind of folder, biggest first, Library finds left out")
    func builds() {
        let finds = [
            GeneratedFolderFind(path: "/Users/test/a/node_modules", ruleName: "node_modules", bytes: 3 * gb, lastModified: nil),
            GeneratedFolderFind(path: "/Users/test/b/node_modules", ruleName: "node_modules", bytes: 2 * gb, lastModified: nil),
            GeneratedFolderFind(path: "/Users/test/c/target", ruleName: "Rust target", bytes: 4 * gb, lastModified: nil),
            GeneratedFolderFind(path: "/Users/test/Library/x/node_modules", ruleName: "node_modules", bytes: 9 * gb, lastModified: nil)
        ]
        let items = MacMap.contributors(of: .rebuildable, map: map([], generated: finds), measurements: [], inventory: nil, home: home)
        #expect(items.map(\.name) == ["node_modules", "Rust target"])
        #expect(items.map(\.bytes) == [5 * gb, 4 * gb])
    }

    @Test("documents are the home folders other kinds don't claim, at most four")
    func documents() {
        let children = ["Library", "Music", "Pictures", ".Trash", "Documents", "Downloads", "Desktop", "Code", "Notes"]
            .enumerated().map { node($1, UInt64($0 + 1)) }
        let items = MacMap.contributors(of: .documents, map: map(children), measurements: [], inventory: nil, home: home)
        #expect(items.map(\.name) == ["Notes", "Code", "Desktop", "Downloads"])
        #expect(MacMap.contributors(of: .other, map: map(children), measurements: [], inventory: nil, home: home).isEmpty)
    }

    @Test("cleanup dots sit on that day's free space, skip days without a sample and reverted receipts")
    func markers() {
        let calendar = Calendar(identifier: .gregorian)
        let day1 = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        let day2 = calendar.date(byAdding: .day, value: 1, to: day1)!
        let day3 = calendar.date(byAdding: .day, value: 2, to: day1)!
        func receipt(_ id: String, _ date: Date, _ bytes: UInt64, status: CleanupStatus = .completed, project: String = "p") -> CleanupReceipt {
            CleanupReceipt(id: id, projectID: project, mode: .toolCommand, createdAt: date.addingTimeInterval(3600), paths: [],
                           estimatedBytes: bytes, status: status, wakeCommand: nil)
        }
        let free = [TrendPoint(date: day1, value: 40), TrendPoint(date: day2, value: 50)]
        let receipts = [
            receipt("a", day1, 2 * gb),
            receipt("b", day1, 3 * gb, project: "cleanup:1"),
            receipt("c", day2, 5 * gb, status: .reverted),
            receipt("d", day3, 1 * gb)
        ]
        let markers = MacMap.cleanupMarkers(receipts, free: free, calendar: calendar)
        #expect(markers.map(\.date) == [day1])
        #expect(markers.first?.value == 40)
        #expect(markers.first?.label.contains(branchSpaceFormatBytes(3 * gb)) == true, "a Clean Up summary counts alone")
    }
}
