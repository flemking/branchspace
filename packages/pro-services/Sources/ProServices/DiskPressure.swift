import Foundation

/// How close the disk is to full. Ordered, so `level >= .critical` reads naturally.
public enum DiskLevel: Int, Comparable, Codable, Sendable {
    case ok
    case low
    case critical
    case emergency

    public static func < (lhs: DiskLevel, rhs: DiskLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Free-space limits, in bytes, below which each level starts.
public struct DiskThresholds: Equatable, Sendable {
    public let low: UInt64
    public let critical: UInt64
    public let emergency: UInt64

    public static let gigabyte: UInt64 = 1_000_000_000

    /// Defaults are 20 GB and 8 GB, capped at 10% and 4% of the disk so a small disk isn't "low" from day one.
    /// Emergency is always 3/8 of critical (3 GB by default).
    public init(lowGB: Double = 20, criticalGB: Double = 8, totalBytes: UInt64) {
        let gigabyte = Double(Self.gigabyte)
        var lowBytes = lowGB * gigabyte
        var criticalBytes = criticalGB * gigabyte
        if totalBytes > 0 {
            lowBytes = min(lowBytes, Double(totalBytes) * 0.10)
            criticalBytes = min(criticalBytes, Double(totalBytes) * 0.04)
        }
        criticalBytes = min(criticalBytes, lowBytes)
        low = UInt64(max(lowBytes, 0))
        critical = UInt64(max(criticalBytes, 0))
        emergency = UInt64(max(criticalBytes * 0.375, 0))
    }

    func limit(for level: DiskLevel) -> UInt64 {
        switch level {
        case .ok: return .max
        case .low: return low
        case .critical: return critical
        case .emergency: return emergency
        }
    }
}

public enum DiskPressure {
    /// A level clears only once free space is this much above the limit that raised it, so the level doesn't
    /// flap while the disk hovers around a threshold.
    public static let hysteresis = 1.25

    /// The level for `available` bytes, given the level before. Getting worse takes effect at once; getting
    /// better one step at a time and only with the hysteresis margin.
    public static func level(available: UInt64, thresholds: DiskThresholds, previous: DiskLevel = .ok) -> DiskLevel {
        let raw: DiskLevel
        if available < thresholds.emergency { raw = .emergency }
        else if available < thresholds.critical { raw = .critical }
        else if available < thresholds.low { raw = .low }
        else { raw = .ok }
        if raw >= previous { return raw }

        var level = previous
        while level > raw, let lower = DiskLevel(rawValue: level.rawValue - 1) {
            let exit = Double(thresholds.limit(for: level)) * hysteresis
            guard Double(available) >= exit else { break }
            level = lower
        }
        return level
    }
}

/// A free-space reading at a point in time.
public struct DiskSample: Equatable, Sendable {
    public let date: Date
    public let availableBytes: UInt64

    public init(date: Date, availableBytes: UInt64) {
        self.date = date
        self.availableBytes = availableBytes
    }
}

/// How fast the disk is filling, from a least-squares line through recent samples.
public struct BurnRate: Equatable, Sendable {
    /// Bytes of free space lost per hour. Positive means filling.
    public let bytesPerHour: Double
    public let availableBytes: UInt64

    /// Only rates above this are worth saying out loud.
    public static let minimumBytesPerHour = 1_000_000_000.0
    /// A projection further away than this isn't useful.
    public static let horizon: TimeInterval = 6 * 3600

    public init?(samples: [DiskSample], now: Date, window: TimeInterval = 30 * 60) {
        let recent = samples.filter { now.timeIntervalSince($0.date) <= window }.sorted { $0.date < $1.date }
        guard recent.count >= 3, let first = recent.first, let last = recent.last, last.date.timeIntervalSince(first.date) >= 5 * 60 else {
            return nil
        }
        let xs = recent.map { $0.date.timeIntervalSince(first.date) }
        let ys = recent.map { Double($0.availableBytes) }
        let meanX = xs.reduce(0, +) / Double(xs.count)
        let meanY = ys.reduce(0, +) / Double(ys.count)
        let variance = xs.reduce(0) { $0 + ($1 - meanX) * ($1 - meanX) }
        guard variance > 0 else { return nil }
        let covariance = zip(xs, ys).reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) }
        bytesPerHour = -(covariance / variance) * 3600
        availableBytes = last.availableBytes
    }

    /// Seconds until the disk is full at this rate, or nil when it isn't filling fast enough to matter.
    public var timeUntilFull: TimeInterval? {
        guard bytesPerHour >= Self.minimumBytesPerHour else { return nil }
        let seconds = Double(availableBytes) / bytesPerHour * 3600
        return seconds <= Self.horizon ? seconds : nil
    }
}

/// Decides when a level deserves a notification: on every step up, then at most every `repeatInterval` while the
/// disk stays low, never during a snooze, and afresh once the disk recovers.
public struct AlertThrottle: Sendable {
    public var repeatInterval: TimeInterval
    private var lastLevel: DiskLevel = .ok
    private var lastAlert: Date?
    private var snoozedUntil: Date?

    public init(repeatInterval: TimeInterval = 2 * 3600) {
        self.repeatInterval = repeatInterval
    }

    public mutating func shouldAlert(level: DiskLevel, now: Date) -> Bool {
        defer { lastLevel = level }
        guard level > .ok else {
            lastAlert = nil
            return false
        }
        if let snoozedUntil, now < snoozedUntil { return false }
        let escalated = level > lastLevel
        let due = lastAlert.map { now.timeIntervalSince($0) >= repeatInterval } ?? true
        guard escalated || due else { return false }
        lastAlert = now
        return true
    }

    public mutating func snooze(until date: Date) {
        snoozedUntil = date
    }
}
