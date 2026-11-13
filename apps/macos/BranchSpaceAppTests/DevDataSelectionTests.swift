import Foundation
import Testing
@testable import BranchSpaceApp
import DeveloperData

@Suite("Developer Data selection")
struct DevDataSelectionTests {
    private func measurement(_ id: String, onDisk: UInt64, keepInUse: UInt64) throws -> DevDataMeasurement {
        let target = try #require(DevDataCatalog.target(id: id))
        return DevDataMeasurement(target: target, locations: [], onDiskBytes: onDisk, freeableBytes: onDisk, isPartial: false,
                                  measuredAt: Date(timeIntervalSince1970: 0), keepInUseBytes: keepInUse)
    }

    @Test("only cleanable targets with something to free are selected by default; your data never is")
    func defaults() throws {
        let measurements = [
            try measurement("uv", onDisk: 3_000, keepInUse: 2_000),
            try measurement("playwright", onDisk: 5_000, keepInUse: 0),
            try measurement("gemini", onDisk: 9_000, keepInUse: 9_000)
        ]
        #expect(DevDataSelection.defaultSelection(measurements) == ["uv"])
        #expect(DevDataSelection.bytes(["uv"], in: measurements) == 2_000, "counts what's freed keeping what's in use")
    }

    @Test("toggling adds and removes cleanable targets only, and stale picks drop out")
    func toggling() throws {
        let measurements = [try measurement("uv", onDisk: 3_000, keepInUse: 2_000), try measurement("gemini", onDisk: 9_000, keepInUse: 9_000)]
        let off = DevDataSelection.toggled("uv", in: ["uv"], measurements: measurements)
        #expect(off.isEmpty)
        #expect(DevDataSelection.toggled("uv", in: off, measurements: measurements) == ["uv"])
        #expect(DevDataSelection.toggled("gemini", in: [], measurements: measurements).isEmpty, "your data can't be picked")
        #expect(DevDataSelection.effective(["uv", "gone", "gemini"], in: measurements) == ["uv"])
        #expect(DevDataSelection.effective(nil, in: measurements) == ["uv"])
    }

    @Test("weekly growth is hidden without history and nets out otherwise")
    func growth() {
        #expect(DevDataSelection.weeklyGrowth([:]) == nil)
        #expect(DevDataSelection.weeklyGrowth(["a": 3_000, "b": -1_000]) == 2_000)
    }

    @Test("block text scales with the block; tiny blocks show none")
    func blockText() {
        #expect(DevDataSelection.blockText(for: CGSize(width: 40, height: 200)) == .none)
        #expect(DevDataSelection.blockText(for: CGSize(width: 80, height: 40)) == .small)
        #expect(DevDataSelection.blockText(for: CGSize(width: 140, height: 80)) == .medium)
        #expect(DevDataSelection.blockText(for: CGSize(width: 260, height: 200)) == .large)
    }
}
