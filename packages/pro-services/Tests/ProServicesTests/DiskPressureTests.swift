import Foundation
import Testing
@testable import ProServices

@Suite("Disk pressure")
struct DiskPressureTests {
    private let gigabyte = DiskThresholds.gigabyte
    private let bigDisk = DiskThresholds(totalBytes: 460 * DiskThresholds.gigabyte)

    @Test("defaults are 20, 8 and 3 GB on a large disk")
    func defaultThresholds() {
        #expect(bigDisk.low == 20 * gigabyte)
        #expect(bigDisk.critical == 8 * gigabyte)
        #expect(bigDisk.emergency == 3 * gigabyte)
    }

    @Test("a small disk uses percentages so it isn't low from day one")
    func smallDisk() {
        let small = DiskThresholds(totalBytes: 64 * gigabyte)
        #expect(small.low == UInt64(6.4 * Double(gigabyte)))
        #expect(small.critical == UInt64(2.56 * Double(gigabyte)))
        #expect(small.critical < small.low)
        #expect(small.emergency < small.critical)
    }

    @Test("critical never exceeds low")
    func criticalCapped() {
        let odd = DiskThresholds(lowGB: 5, criticalGB: 8, totalBytes: 460 * gigabyte)
        #expect(odd.critical <= odd.low)
    }

    @Test("levels follow free space")
    func levels() {
        func level(_ gb: Double) -> DiskLevel {
            DiskPressure.level(available: UInt64(gb * Double(gigabyte)), thresholds: bigDisk)
        }
        #expect(level(50) == .ok)
        #expect(level(19.9) == .low)
        #expect(level(7.9) == .critical)
        #expect(level(2.9) == .emergency)
        #expect(level(0) == .emergency)
    }

    @Test("a level clears only with a margin and one step at a time")
    func hysteresis() {
        func next(_ gb: Double, from previous: DiskLevel) -> DiskLevel {
            DiskPressure.level(available: UInt64(gb * Double(gigabyte)), thresholds: bigDisk, previous: previous)
        }
        #expect(next(20.5, from: .low) == .low)      // above 20 but under 25: still low
        #expect(next(25.1, from: .low) == .ok)
        #expect(next(9, from: .critical) == .critical) // above 8 but under 10: still critical
        #expect(next(8.5, from: .critical) == .critical)
        #expect(next(10.1, from: .critical) == .low)
        #expect(next(50, from: .emergency) == .ok)   // a big jump clears every step
        #expect(next(3.5, from: .emergency) == .emergency)
        #expect(next(1, from: .ok) == .emergency)    // getting worse is immediate
    }

    @Test("burn rate needs enough samples over enough time")
    func burnRateNeedsData() {
        let now = Date()
        let two = [
            DiskSample(date: now.addingTimeInterval(-600), availableBytes: 10 * gigabyte),
            DiskSample(date: now, availableBytes: 9 * gigabyte)
        ]
        #expect(BurnRate(samples: two, now: now) == nil)
        let tooClose = (0..<5).map { DiskSample(date: now.addingTimeInterval(Double($0) * -30), availableBytes: 10 * gigabyte) }
        #expect(BurnRate(samples: tooClose, now: now) == nil)
    }

    @Test("burn rate is the fitted slope and gives a time until full")
    func burnRateSlope() throws {
        let now = Date()
        // 6 GB lost over 30 minutes = 12 GB/h, starting from 12 GB free.
        let gb = Double(gigabyte)
        let samples = (0...6).map { (step: Int) -> DiskSample in
            let offset = Double(step - 6) * 300
            let available = 12 * gb - Double(step) * gb
            return DiskSample(date: now.addingTimeInterval(offset), availableBytes: UInt64(available))
        }
        let rate = try #require(BurnRate(samples: samples, now: now))
        #expect(abs(rate.bytesPerHour - 12 * Double(gigabyte)) < 0.01 * Double(gigabyte))
        #expect(rate.availableBytes == 6 * gigabyte)
        let eta = try #require(rate.timeUntilFull)
        #expect(abs(eta - 1800) < 60)
    }

    @Test("a slow leak or a growing disk says nothing")
    func burnRateQuiet() throws {
        let now = Date()
        let slow = (0...6).map { step in
            DiskSample(date: now.addingTimeInterval(Double(step - 6) * 300), availableBytes: 50 * gigabyte - UInt64(step) * gigabyte / 100)
        }
        #expect(try #require(BurnRate(samples: slow, now: now)).timeUntilFull == nil)
        let growing = (0...6).map { step in
            DiskSample(date: now.addingTimeInterval(Double(step - 6) * 300), availableBytes: 10 * gigabyte + UInt64(step) * gigabyte)
        }
        #expect(try #require(BurnRate(samples: growing, now: now)).timeUntilFull == nil)
        // Filling, but not for another day.
        let far = (0...6).map { step in
            DiskSample(date: now.addingTimeInterval(Double(step - 6) * 300), availableBytes: 400 * gigabyte - UInt64(step) * gigabyte)
        }
        #expect(try #require(BurnRate(samples: far, now: now)).timeUntilFull == nil)
    }

    /// `#expect` can't call a mutating method, so each check reads the answer into a constant first.
    private func alerts(_ throttle: inout AlertThrottle, _ level: DiskLevel, at date: Date) -> Bool {
        throttle.shouldAlert(level: level, now: date)
    }

    @Test("alerts fire on each step up, then at most every two hours")
    func alertThrottle() {
        var throttle = AlertThrottle()
        let start = Date()
        let ok = alerts(&throttle, .ok, at: start)
        let first = alerts(&throttle, .low, at: start)
        let quiet = alerts(&throttle, .low, at: start.addingTimeInterval(600))
        let stepUp = alerts(&throttle, .critical, at: start.addingTimeInterval(700))
        let stillCritical = alerts(&throttle, .critical, at: start.addingTimeInterval(1200))
        let repeated = alerts(&throttle, .critical, at: start.addingTimeInterval(700 + 7200))
        let better = alerts(&throttle, .low, at: start.addingTimeInterval(700 + 7300))
        let worseAgain = alerts(&throttle, .critical, at: start.addingTimeInterval(700 + 7400))
        #expect(!ok)
        #expect(first)
        #expect(!quiet)
        #expect(stepUp)
        #expect(!stillCritical)
        #expect(repeated)
        #expect(!better)
        #expect(worseAgain)
    }

    @Test("recovery resets the throttle")
    func alertResets() {
        var throttle = AlertThrottle()
        let start = Date()
        let first = alerts(&throttle, .low, at: start)
        let recovered = alerts(&throttle, .ok, at: start.addingTimeInterval(60))
        let again = alerts(&throttle, .low, at: start.addingTimeInterval(120))
        #expect(first)
        #expect(!recovered)
        #expect(again)
    }

    @Test("a snooze silences alerts until it ends")
    func snooze() {
        var throttle = AlertThrottle()
        let start = Date()
        let first = alerts(&throttle, .low, at: start)
        throttle.snooze(until: start.addingTimeInterval(7200))
        let snoozed = alerts(&throttle, .emergency, at: start.addingTimeInterval(60))
        let after = alerts(&throttle, .emergency, at: start.addingTimeInterval(7300))
        #expect(first)
        #expect(!snoozed)
        #expect(after)
    }
}
