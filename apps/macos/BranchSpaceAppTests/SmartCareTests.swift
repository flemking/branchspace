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

    @Test("the weekly safe clean is due first time, then only a week after the last run")
    func weeklyDue() {
        #expect(WeeklySafeClean.isDue(lastRun: nil, now: now))
        #expect(WeeklySafeClean.nextRun(lastRun: nil, now: now) == nil, "due now: it runs with the next Smart Scan")
        let last = now.addingTimeInterval(-6 * day)
        #expect(!WeeklySafeClean.isDue(lastRun: last, now: now))
        #expect(WeeklySafeClean.nextRun(lastRun: last, now: now) == now.addingTimeInterval(day))
        #expect(WeeklySafeClean.isDue(lastRun: now.addingTimeInterval(-7 * day), now: now))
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
