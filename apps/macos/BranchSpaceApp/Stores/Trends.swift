import Foundation
import Observation
import BranchSpacePersistence

/// The redesign's daily histories, kept locally for 90 days in `daily_samples`: free space (My Mac, Smart Care, menu
/// bar), Docker's build cache (Docker) and when each app was last used (Apps). Each series is written at most once an
/// hour; the day's latest value wins.
@MainActor
@Observable
final class TrendsStore {
    enum Series {
        static let free = "free"
        static let dockerCache = "docker-cache"
        static let appUsed = "app-used"
    }

    private(set) var free: [TrendPoint] = []
    private(set) var dockerCache: [TrendPoint] = []
    /// App path → the days it was seen last used, over the last 12 weeks.
    private(set) var appUseDays: [String: Set<Date>] = [:]

    @ObservationIgnored private var lastWrite: [String: Date] = [:]
    @ObservationIgnored private let save: ([DailySampleRecord]) async -> Void
    @ObservationIgnored private let load: (String, Date) async -> [DailySampleRecord]
    private let calendar = Calendar.current

    init(save: @escaping ([DailySampleRecord]) async -> Void, load: @escaping (String, Date) async -> [DailySampleRecord]) {
        self.save = save
        self.load = load
    }

    convenience init(history: HistoryStore) {
        self.init(save: { await history.saveDailySamples($0) }, load: { await history.dailySamples(series: $0, since: $1) })
    }

    /// True once there's at least a week of real samples; until then charts say "Sample history".
    var hasWeekOfFreeSpace: Bool { free.count >= 7 }

    func reload(now: Date = Date()) async {
        let since = now.addingTimeInterval(-90 * 86_400)
        free = await load(Series.free, since).map { TrendPoint(date: $0.day, value: Double($0.value)) }
        dockerCache = await load(Series.dockerCache, since).map { TrendPoint(date: $0.day, value: Double($0.value)) }
        var uses: [String: Set<Date>] = [:]
        for record in await load(Series.appUsed, now.addingTimeInterval(-84 * 86_400)) {
            uses[record.key, default: []].insert(Date(timeIntervalSince1970: TimeInterval(record.value)))
        }
        appUseDays = uses
    }

    func record(freeBytes: UInt64, now: Date = Date()) {
        record(series: Series.free, values: ["": Int64(clamping: freeBytes)], now: now) { [weak self] point in
            self?.free = Self.merging(point, into: self?.free ?? [])
        }
    }

    func record(dockerCacheBytes: UInt64, now: Date = Date()) {
        record(series: Series.dockerCache, values: ["": Int64(clamping: dockerCacheBytes)], now: now) { [weak self] point in
            self?.dockerCache = Self.merging(point, into: self?.dockerCache ?? [])
        }
    }

    /// Records, per app, the day it was last used (from Spotlight). Distinct days over time = "days opened".
    func record(appsLastUsed: [String: Date], now: Date = Date()) {
        let values = appsLastUsed.mapValues { Int64(calendar.startOfDay(for: $0).timeIntervalSince1970) }
        record(series: Series.appUsed, values: values, now: now, minInterval: 3600) { [weak self] _ in
            guard let self else { return }
            for (path, used) in appsLastUsed { self.appUseDays[path, default: []].insert(self.calendar.startOfDay(for: used)) }
        }
    }

    /// Free space and the build cache record every reading (the day's latest wins, so a cleanup shows at once); app
    /// launches, one row per app, at most hourly.
    private func record(series: String, values: [String: Int64], now: Date, minInterval: TimeInterval = 0,
                        apply: @escaping (TrendPoint) -> Void) {
        if let last = lastWrite[series], now.timeIntervalSince(last) < minInterval { return }
        lastWrite[series] = now
        let day = calendar.startOfDay(for: now)
        let records = values.map { DailySampleRecord(series: series, key: $0.key, day: day, value: $0.value) }
        apply(TrendPoint(date: day, value: Double(values[""] ?? 0)))
        Task { await save(records) }
    }

    private static func merging(_ point: TrendPoint, into points: [TrendPoint]) -> [TrendPoint] {
        points.filter { $0.date != point.date } + [point]
    }
}

/// When the disk will be full at the current pace: a least-squares line over the last two weeks of free space.
enum Forecast {
    /// Days until free space reaches zero, or nil when it isn't shrinking (or there are fewer than 3 days).
    static func daysUntilFull(_ points: [TrendPoint], window: Int = 14) -> Int? {
        guard let slope = slopePerDay(points, window: window), slope < 0, let last = points.last else { return nil }
        let days = last.value / -slope
        return days.isFinite ? min(Int(days.rounded(.down)), 999) : nil
    }

    /// The dashed forecast: from the last point to zero (or 30 days out, whichever comes first).
    static func line(_ points: [TrendPoint], window: Int = 14, horizon: Int = 30) -> [TrendPoint] {
        guard let slope = slopePerDay(points, window: window), slope < 0, let last = points.last else { return [] }
        let days = min(Double(horizon), last.value / -slope)
        let end = last.date.addingTimeInterval(days * 86_400)
        return [last, TrendPoint(date: end, value: max(0, last.value + slope * days))]
    }

    static func slopePerDay(_ points: [TrendPoint], window: Int = 14) -> Double? {
        let recent = Array(points.sorted { $0.date < $1.date }.suffix(window))
        guard recent.count >= 3, let first = recent.first else { return nil }
        let xs = recent.map { $0.date.timeIntervalSince(first.date) / 86_400 }
        let ys = recent.map(\.value)
        let meanX = xs.reduce(0, +) / Double(xs.count)
        let meanY = ys.reduce(0, +) / Double(ys.count)
        let numerator = zip(xs, ys).reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) }
        let denominator = xs.reduce(0) { $0 + ($1 - meanX) * ($1 - meanX) }
        return denominator > 0 ? numerator / denominator : nil
    }
}
