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

    @Test("Autopilot reads off unless Pro has a rule on, and the weekly clean needs Smart Scan")
    func autopilot() {
        func line(isPro: Bool = true, weekly: Bool = false, smartScan: Bool = true, autoPrunes: Bool = false, lastRun: Date? = nil) -> String? {
            MenuBarSummary.autopilot(isPro: isPro, weeklySafeClean: weekly, smartScan: smartScan, autoPrunes: autoPrunes,
                                     watchesDisk: true, lastRun: lastRun, now: now)
        }
        #expect(line(isPro: false, weekly: true, autoPrunes: true) == nil)
        #expect(line() == nil)
        #expect(line(weekly: true) == "Autopilot · next clean with the next Smart Scan")
        #expect(line(weekly: true, lastRun: now.addingTimeInterval(-86_400))?.hasPrefix("Autopilot · next clean ") == true)
        #expect(line(weekly: true, lastRun: now.addingTimeInterval(-86_400)) != "Autopilot · next clean with the next Smart Scan")
        #expect(line(weekly: true, smartScan: false) == nil)
        #expect(line(autoPrunes: true) == "Autopilot · prunes caches when space is low")
    }
}
