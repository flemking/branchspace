import Foundation
import Testing
@testable import BranchSpaceApp
import BranchSpaceModels

@Suite("Smart Care")
struct SmartCareTests {
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let day: TimeInterval = 86_400

    private func receipt(_ project: String, gigabytes: Double, daysAgo: Double, status: CleanupStatus = .completed) -> CleanupReceipt {
        CleanupReceipt(id: UUID().uuidString, projectID: project, mode: .toolCommand, createdAt: now.addingTimeInterval(-daysAgo * day),
                       paths: [], estimatedBytes: UInt64(gigabytes * 1_000_000_000), status: status, wakeCommand: nil, repositoryName: "npm")
    }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test("the weekly clean runs from the Sunday 03:00 after the last run, only when the Mac is idle")
    func weeklyDue() throws {
        let calendar = utc
        let next = try #require(WeeklySafeClean.nextRun(lastRun: now, now: now, calendar: calendar))
        #expect(calendar.component(.weekday, from: next) == 1 && calendar.component(.hour, from: next) == 3)
        #expect(next > now && next.timeIntervalSince(now) <= 7 * day)
        #expect(!WeeklySafeClean.isDue(lastRun: nil, now: next.addingTimeInterval(day), idleSeconds: 3600, calendar: calendar), "never before it's armed")
        #expect(!WeeklySafeClean.isDue(lastRun: now, now: next.addingTimeInterval(-60), idleSeconds: 3600, calendar: calendar))
        #expect(!WeeklySafeClean.isDue(lastRun: now, now: next, idleSeconds: 60, calendar: calendar), "not while you're using the Mac")
        #expect(WeeklySafeClean.isDue(lastRun: now, now: next.addingTimeInterval(2 * day), idleSeconds: 3600, calendar: calendar), "catches up after sleep")
    }

    @Test("a dismissed Noticed item hides for a week, then comes back; expired dismissals drop out")
    func dismissals() {
        let item = CareInsight(id: "ready", kind: .readyToClean, title: "", detail: "", size: nil, actionTitle: "", action: .myMac)
        let dismissed = CareDismissals.dismissing("ready", in: ["old": now.addingTimeInterval(-8 * day)], now: now)
        #expect(dismissed.keys.sorted() == ["ready"])
        #expect(CareDismissals.visible([item], dismissed: dismissed, now: now.addingTimeInterval(6 * day)).isEmpty)
        #expect(CareDismissals.visible([item], dismissed: dismissed, now: now.addingTimeInterval(7 * day)) == [item])
    }

    @Test("the monthly report is due from the first Monday 09:00, once a month, and covers last month only")
    func monthlyReport() throws {
        let calendar = utc
        let gb = 1_000_000_000.0
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 9)))
        #expect(!MonthlyReport.isDue(lastMonth: "2026-10", now: monday.addingTimeInterval(-60), calendar: calendar))
        #expect(MonthlyReport.isDue(lastMonth: "2026-10", now: monday, calendar: calendar))
        #expect(!MonthlyReport.isDue(lastMonth: "2026-11", now: monday.addingTimeInterval(day), calendar: calendar))

        func date(_ month: Int, _ dayOfMonth: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: month, day: dayOfMonth, hour: 12))! }
        func made(_ project: String, _ gigabytes: Double, _ at: Date) -> CleanupReceipt {
            CleanupReceipt(id: UUID().uuidString, projectID: project, mode: .toolCommand, createdAt: at, paths: [],
                           estimatedBytes: UInt64(gigabytes * gb), status: .completed, wakeCommand: nil, repositoryName: "npm")
        }
        let receipts = [made("devdata:npm", 2, date(10, 5)), made("devdata:\(CareRecovery.autopilotPrefix)npm", 1, date(10, 12)),
                        made("devdata:uv", 5, date(11, 1))]
        let free = [TrendPoint(date: date(10, 1), value: 80 * gb), TrendPoint(date: date(10, 30), value: 62 * gb),
                    TrendPoint(date: date(11, 1), value: 50 * gb)]
        let report = try #require(MonthlyReport.make(receipts: receipts, free: free, now: monday, calendar: calendar))
        #expect(report.body.contains("\(branchSpaceFormatBytes(3_000_000_000)) came back over 2 cleanups, \(branchSpaceFormatBytes(1_000_000_000)) of it by Autopilot."))
        #expect(report.body.contains("from \(branchSpaceFormatBytes(80_000_000_000)) to \(branchSpaceFormatBytes(62_000_000_000))"))
        #expect(MonthlyReport.make(receipts: [], free: [], now: monday, calendar: calendar) == nil)
    }

    @Test("weeks split your cleanups from Autopilot's; put-back receipts don't count")
    func weeks() {
        let receipts = [
            receipt("devdata:npm", gigabytes: 2, daysAgo: 0),
            receipt("devdata:\(CareRecovery.autopilotPrefix)npm", gigabytes: 1, daysAgo: 0),
            receipt("project-1", gigabytes: 5, daysAgo: 0, status: .reverted),
            receipt("devdata:uv", gigabytes: 3, daysAgo: 70)
        ]
        let weeks = CareRecovery.weeks(receipts, now: now)
        #expect(weeks.count == 8)
        #expect(weeks.last?.manualBytes == 2_000_000_000)
        #expect(weeks.last?.autopilotBytes == 1_000_000_000)
        #expect(weeks.dropLast().allSatisfy { $0.totalBytes == 0 }, "70 days ago is outside the 8 weeks")
    }

    @Test("the feed only shows what real data backs")
    func feed() {
        #expect(CareInsights.make(CareInputs(now: now)).isEmpty)

        let free = (0..<10).map { TrendPoint(date: now.addingTimeInterval(Double($0 - 9) * day), value: 100e9 - Double($0) * 5e9) }
        let cache = [TrendPoint(date: now.addingTimeInterval(-day), value: 1e9), TrendPoint(date: now, value: 4e9)]
        let feed = CareInsights.make(CareInputs(
            free: free, dockerCache: cache, growth: ["npm": 2_000_000_000, "uv": 10_000_000], names: ["npm": "npm cache"],
            readyBytes: 6_000_000_000, receipts: [receipt("devdata:auto:npm", gigabytes: 1, daysAgo: 2)], now: now))
        #expect(feed.map(\.kind) == [.diskFilling, .readyToClean, .dockerCacheGrew, .developerDataGrew, .autopilot])
        #expect(feed.first?.title == "Your disk is full in 11 days at this pace")
        #expect(feed[3].title == "npm cache grew this week", "uv's 10 MB is too small to mention")
    }
}
