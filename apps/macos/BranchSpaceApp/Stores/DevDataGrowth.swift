import Foundation
import BranchSpacePersistence

/// What grew in Developer Data: each target's size now against a scan from a few days ago.
enum DevDataGrowth {
    /// Growth per target against its oldest sample between 1 and 8 days old; targets without one are left out.
    // ponytail: samples are only as frequent as Developer Data scans (when someone looks, or the disk runs low), so a
    // week can have one sample or none; a scheduled background measurement would make this steadier.
    static func deltas(samples: [DevDataSizeRecord], current: [String: UInt64], now: Date) -> [String: Int64] {
        let newest = now.addingTimeInterval(-86_400)
        let oldest = now.addingTimeInterval(-8 * 86_400)
        var baseline: [String: DevDataSizeRecord] = [:]
        for sample in samples where sample.measuredAt >= oldest && sample.measuredAt <= newest {
            if let kept = baseline[sample.targetID], kept.measuredAt <= sample.measuredAt { continue }
            baseline[sample.targetID] = sample
        }
        return current.reduce(into: [:]) { result, entry in
            guard let base = baseline[entry.key] else { return }
            result[entry.key] = Int64(clamping: entry.value) - Int64(clamping: base.bytes)
        }
    }

    /// The line a low-disk warning adds: the largest growth of at least 1 GB.
    static func summary(_ deltas: [String: Int64], names: [String: String]) -> String? {
        guard let largest = deltas.max(by: { $0.value < $1.value }), largest.value >= 1_000_000_000 else { return nil }
        return "\(names[largest.key] ?? largest.key) grew \(branchSpaceFormatBytes(UInt64(largest.value))) this week."
    }
}
