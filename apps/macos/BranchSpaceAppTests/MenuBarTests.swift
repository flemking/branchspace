import Foundation
import Testing
@testable import BranchSpaceApp

@Suite("Menu bar")
struct MenuBarTests {
    let now = Date(timeIntervalSince1970: 2_000_000_000)

    @Test("the label adds what's ready only from 1 GB")
    func label() {
        #expect(MenuBarSummary.label(freeBytes: 26_000_000_000, readyBytes: 71_000_000_000)
                == "\(branchSpaceFormatBytes(26_000_000_000)) · \(branchSpaceFormatBytes(71_000_000_000)) ready")
        #expect(MenuBarSummary.label(freeBytes: 26_000_000_000, readyBytes: 400_000_000) == branchSpaceFormatBytes(26_000_000_000))
    }

    @Test("a downloaded update restarts BranchSpace; one that's only out opens Sparkle's window instead")
    @MainActor func update() {
        let updater = Updater()
        var restarts = 0
        updater.waiting = .available(version: "1.4")
        updater.installWaiting()
        #expect(restarts == 0)
        #expect(updater.waiting?.title == "BranchSpace 1.4 is out")

        updater.waiting = .ready(version: "1.4")
        updater.restartAndInstall = { restarts += 1 }
        updater.installWaiting()
        #expect(restarts == 1)
        #expect(updater.waiting?.action == "Restart to Update")
    }

    @Test("the sparkline keeps the last 7 days, oldest first")
    func lastWeek() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let points = (0..<10).map { back in
            TrendPoint(date: calendar.date(byAdding: .day, value: -back, to: today)!, value: Double(back))
        }
        let week = MenuBarSummary.lastWeek(points, now: now)
        #expect(week.count == 7)
        #expect(week.first?.value == 6)
        #expect(week.last?.date == today)
    }

    @Test("Autopilot reads off unless Pro has a rule on; it names the next clean, or that it's paused")
    func autopilot() {
        func line(isPro: Bool = true, weekly: Bool = false, autoPrunes: Bool = false, lastRun: Date? = nil, pausedUntil: Date? = nil) -> String? {
            MenuBarSummary.autopilot(isPro: isPro, weeklySafeClean: weekly, autoPrunes: autoPrunes, watchesDisk: true,
                                     lastRun: lastRun, pausedUntil: pausedUntil, now: now)
        }
        #expect(line(isPro: false, weekly: true, autoPrunes: true) == nil)
        #expect(line() == nil)
        #expect(line(weekly: true, lastRun: now)?.hasPrefix("Autopilot · next clean ") == true)
        #expect(line(weekly: true, lastRun: now.addingTimeInterval(-8 * 86_400)) == "Autopilot · cleans once the Mac is idle")
        #expect(line(weekly: true, pausedUntil: now.addingTimeInterval(3600))?.hasPrefix("Autopilot · paused until ") == true)
        #expect(line(autoPrunes: true, pausedUntil: now.addingTimeInterval(-1)) == "Autopilot · prunes caches when space is low")
    }
}
