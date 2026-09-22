import Foundation
import Testing
import BranchSpaceModels
import BranchSpacePersistence
import ScannerCore
@testable import BranchSpaceApp

@Suite("Scan cache")
struct ScanCacheTests {
    private func withStore(_ body: (SQLiteStore, URL) throws -> Void) throws {
        let folder = try TemporaryFolder("branchspace-scan-cache")
        defer { folder.remove() }
        let store = try SQLiteStore(url: folder.url.appendingPathComponent("history.sqlite"))
        try body(store, folder.url)
    }

    @Test("a ScanResult round-trips through encode, saveScanCache, scanCache and decode")
    func roundTrip() throws {
        try withStore { store, folder in
            let root = folder.appendingPathComponent("Projects", isDirectory: true)
            let result = Fixtures.result(for: root, projects: ["one", "two"])
            let savedAt = Date(timeIntervalSince1970: 1_760_000_123)

            try store.saveScanCache(root: root, version: ScanCacheCodec.version, savedAt: savedAt, payload: ScanCacheCodec.encode(result))
            let record = try #require(try store.scanCache(root: root))
            let cached = try #require(ScanCacheCodec.decode(record))

            #expect(cached.result == result)
            #expect(cached.savedAt == savedAt)
            #expect(ScanCacheCodec.version == 1)
        }
    }

    @Test("a version mismatch yields no cache")
    func versionMismatch() throws {
        try withStore { store, folder in
            let root = folder.appendingPathComponent("Projects", isDirectory: true)
            let payload = try ScanCacheCodec.encode(Fixtures.result(for: root, projects: ["one"]))
            try store.saveScanCache(root: root, version: ScanCacheCodec.version + 1, savedAt: Date(), payload: payload)
            let record = try #require(try store.scanCache(root: root))
            #expect(ScanCacheCodec.decode(record) == nil)
        }
    }

    @Test("a payload that doesn't decode yields no cache")
    func undecodablePayload() throws {
        try withStore { store, folder in
            let root = folder.appendingPathComponent("Projects", isDirectory: true)
            try store.saveScanCache(root: root, version: ScanCacheCodec.version, savedAt: Date(), payload: Data("not json".utf8))
            let record = try #require(try store.scanCache(root: root))
            #expect(ScanCacheCodec.decode(record) == nil)
        }
    }
}
