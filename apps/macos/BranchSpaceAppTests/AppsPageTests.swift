import Foundation
import Testing
@testable import BranchSpaceApp
import DeveloperData

@Suite("Apps page")
struct AppsPageTests {
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let calendar = Calendar.current

    private func app(_ name: String, daysAgo: Double?, bytes: UInt64 = MacCleanupPlanner.appMinimumBytes, apple: Bool = false, appStore: Bool = false,
                     estimate: Bool = false) -> InstalledApp {
        InstalledApp(url: URL(fileURLWithPath: "/Applications/\(name).app"), name: name, bundleID: apple ? "com.apple.\(name)" : "dev.\(name)",
                     version: nil, bundleBytes: bytes, dataLocations: [], isApple: apple, isAppStore: appStore,
                     lastUsed: daysAgo.map { now.addingTimeInterval(-$0 * 86_400) }, lastUsedIsEstimate: estimate)
    }

    @Test("apps fall into the board's segments; 30+ days or never seen counts as not used; small and macOS apps are other")
    func segments() {
        #expect(AppsSegment.of(app("a", daysAgo: 0.5), now: now) == .week)
        #expect(AppsSegment.of(app("a", daysAgo: 6), now: now) == .week)
        #expect(AppsSegment.of(app("a", daysAgo: 7), now: now) == .month)
        #expect(AppsSegment.of(app("a", daysAgo: Double(MacCleanupPlanner.idleDays) - 1), now: now) == .month)
        #expect(AppsSegment.of(app("a", daysAgo: Double(MacCleanupPlanner.idleDays)), now: now) == .idle)
        #expect(AppsSegment.of(app("a", daysAgo: nil), now: now) == .idle)
        #expect(AppsSegment.of(app("a", daysAgo: 100, bytes: MacCleanupPlanner.appMinimumBytes - 1), now: now) == .other)
        #expect(AppsSegment.of(app("Safari", daysAgo: 100, apple: true), now: now) == .other)
        #expect(AppsSegment.of(app("iMovie", daysAgo: 100, apple: true, appStore: true), now: now) == .idle)
        #expect(AppsSegment(filter: .unused) == .idle)
        #expect(AppsSegment(filter: .leftovers) == .leftovers)
        #expect(AppsSegment(filter: .app("x")) == nil)
    }

    @Test("bar parts sum apps by segment, then leftovers and installers (kept even empty), then other apps")
    func parts() {
        let inventory = AppInventory(
            apps: [app("a", daysAgo: 1, bytes: 1_000_000_000), app("b", daysAgo: 2, bytes: 500_000_000), app("c", daysAgo: 100, bytes: 700_000_000),
                   app("d", daysAgo: 1, bytes: 2), app("e", daysAgo: 1, bytes: 1)],
            leftovers: [AppLeftover(url: URL(fileURLWithPath: "/l"), kind: "Caches", bytes: 3, lastModified: nil)],
            installers: [], scannedAt: now)
        let parts = AppsPage.parts(inventory, now: now)
        #expect(parts.map(\.id) == ["week", "idle", "leftovers", "installers", "other"])
        #expect(parts.map(\.value) == [1_500_000_000, 700_000_000, 3, 0, 3])
        #expect(parts.last?.label == "2 other apps")
    }

    @Test("weekly days count distinct days per week, oldest first, last 12 weeks only")
    func weeks() {
        let today = calendar.startOfDay(for: now)
        func day(_ ago: Int) -> Date { calendar.date(byAdding: .day, value: -ago, to: today)! }
        let weeks = AppsPage.weeklyDays([day(0), day(3), day(7), day(83), day(84), day(-1)], now: now, calendar: calendar)
        #expect(weeks.count == 12)
        #expect(weeks[11] == 2)
        #expect(weeks[10] == 1)
        #expect(weeks[0] == 1)
        #expect(weeks.reduce(0, +) == 4, "84+ days ago and the future are ignored")
    }

    @Test("history needs two weeks; macOS's own apps are never offered; estimates say about")
    func rules() {
        #expect(!AppsPage.hasHistory(since: nil, now: now))
        #expect(!AppsPage.hasHistory(since: now.addingTimeInterval(-13 * 86_400), now: now))
        #expect(AppsPage.hasHistory(since: now.addingTimeInterval(-14 * 86_400), now: now))
        #expect(!AppsPage.isOffered(app("Safari", daysAgo: 1, apple: true)))
        #expect(AppsPage.isOffered(app("iMovie", daysAgo: 1, apple: true, appStore: true)))
        #expect(AppsPage.isOffered(app("Cursor", daysAgo: 1)))
        #expect(AppsPage.lastUsedText(app("a", daysAgo: 5, estimate: true), now: now) == "Last used about 5 days ago")
        #expect(AppsPage.lastUsedText(app("a", daysAgo: 0.2), now: now) == "Last used today")
        #expect(AppsPage.lastUsedText(app("a", daysAgo: nil), now: now) == "Never seen in use")
    }
}
