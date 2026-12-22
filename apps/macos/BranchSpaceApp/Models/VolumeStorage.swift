import Foundation

struct VolumeStorage: Equatable {
    let totalBytes: UInt64
    let availableBytes: UInt64

    var usedBytes: UInt64 {
        totalBytes > availableBytes ? totalBytes - availableBytes : 0
    }

    var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }

    static func read(from root: URL) -> VolumeStorage? {
        guard let values = try? root.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]),
        let total = values.volumeTotalCapacity,
        let available = values.volumeAvailableCapacityForImportantUsage else {
            return nil
        }
        // macOS reports 0 "important usage" space for external drives and disk images; the plain figure is right there.
        let free = max(available, Int64(values.volumeAvailableCapacity ?? 0), 0)
        return VolumeStorage(totalBytes: UInt64(max(total, 0)), availableBytes: UInt64(free))
    }
}
