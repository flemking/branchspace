import Foundation
import BranchSpacePersistence
import ScannerCore

/// A scan result saved for the next launch, and when it was saved.
struct CachedScan: Sendable {
    let result: ScanResult
    let savedAt: Date
}

/// Turns a `ScanResult` into the `scan_cache` payload and back.
///
/// Anything that doesn't decode cleanly — another format version, or a payload this build can't read — is simply
/// "no cache": the app then scans as it would on a first launch.
enum ScanCacheCodec {
    /// Bump when `ScanResult`'s encoded shape changes; older payloads are then ignored.
    static let version = 1

    static func encode(_ result: ScanResult) throws -> Data {
        try JSONEncoder().encode(result)
    }

    static func decode(_ record: ScanCacheRecord) -> CachedScan? {
        guard record.version == version,
              let result = try? JSONDecoder().decode(ScanResult.self, from: record.payload) else { return nil }
        return CachedScan(result: result, savedAt: record.savedAt)
    }
}
