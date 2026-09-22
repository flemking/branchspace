import Darwin
import Foundation
import Testing
@testable import SafetyEngine

@Suite("Libproc pid listing")
struct LibprocProcessSourceTests {
    @Test("a listing that fits comfortably in the first buffer returns every pid")
    func returnsPIDsWhenBufferHasRoom() {
        let fake = FakeLibproc(sizingPIDCount: 5, truePIDs: [1, 2, 3, 4, 5])

        let pids = LibprocProcessSource.listPIDs(maxAttempts: 3, list: fake.list)

        #expect(pids == [1, 2, 3, 4, 5])
        #expect(fake.fillCallCount == 1)
    }

    @Test("a buffer that fills to exact capacity retries with a doubled buffer and succeeds")
    func retriesOnExactFillAndSucceeds() {
        // Sizing suggests a small buffer (10 + 64 slack = 74 slots), but by the time the fill call runs,
        // more same-uid processes exist than that — the buffer fills exactly, so this must retry rather
        // than silently return a truncated 74-pid list.
        let truePIDs = Array(pid_t(1)...pid_t(79))
        let fake = FakeLibproc(sizingPIDCount: 10, truePIDs: truePIDs)

        let pids = LibprocProcessSource.listPIDs(maxAttempts: 3, list: fake.list)

        #expect(pids == truePIDs)
        #expect(fake.fillCallCount == 2)
    }

    @Test("a buffer that stays exactly full after every retry fails closed instead of truncating")
    func failsClosedWhenStillFullAfterRetries() {
        // Far more real pids than any of the retried capacities can hold: every fill attempt fills exactly
        // full, so truncation can never be ruled out. Must return nil, not a truncated list.
        let truePIDs = Array(pid_t(1)...pid_t(5000))
        let fake = FakeLibproc(sizingPIDCount: 10, truePIDs: truePIDs)

        let pids = LibprocProcessSource.listPIDs(maxAttempts: 3, list: fake.list)

        #expect(pids == nil)
        #expect(fake.fillCallCount == 3)
    }

    @Test("a failed sizing call returns nil without attempting a fill")
    func failsClosedWhenSizingFails() {
        let fake = FakeLibproc(sizingPIDCount: 0, truePIDs: [])

        let pids = LibprocProcessSource.listPIDs(maxAttempts: 3, list: fake.list)

        #expect(pids == nil)
        #expect(fake.fillCallCount == 0)
    }

    @Test("a failed fill call returns nil, the same as a failed listing")
    func failsClosedWhenFillFails() {
        let fake = FakeLibproc(sizingPIDCount: 5, truePIDs: [])
        fake.fillReturnOverride = -1

        let pids = LibprocProcessSource.listPIDs(maxAttempts: 3, list: fake.list)

        #expect(pids == nil)
        #expect(fake.fillCallCount == 1)
    }

    @Test("zero pids in the buffer are dropped as unused slots")
    func dropsZeroSentinelSlots() {
        // The true list is shorter than the buffer, so the kernel-style fill leaves trailing zeroed slots.
        let fake = FakeLibproc(sizingPIDCount: 2, truePIDs: [42, 99])

        let pids = LibprocProcessSource.listPIDs(maxAttempts: 3, list: fake.list)

        #expect(pids == [42, 99])
    }
}

/// Stands in for `proc_listpids`: `sizingPIDCount` is what the nil-buffer sizing call reports, and `truePIDs`
/// is what a fill call writes (truncated to whatever fits in the buffer it's given, exactly like the kernel).
private final class FakeLibproc {
    private let sizingPIDCount: Int32
    private let truePIDs: [pid_t]
    var fillReturnOverride: Int32?
    private(set) var fillCallCount = 0

    init(sizingPIDCount: Int32, truePIDs: [pid_t]) {
        self.sizingPIDCount = sizingPIDCount
        self.truePIDs = truePIDs
    }

    func list(_ buffer: UnsafeMutableRawBufferPointer?) -> Int32 {
        guard let buffer else {
            return sizingPIDCount * Int32(MemoryLayout<pid_t>.stride)
        }
        fillCallCount += 1
        if let override = fillReturnOverride { return override }

        let capacity = buffer.count / MemoryLayout<pid_t>.stride
        let toWrite = truePIDs.prefix(capacity)
        let typed = buffer.bindMemory(to: pid_t.self)
        for (index, pid) in toWrite.enumerated() {
            typed[index] = pid
        }
        return Int32(toWrite.count * MemoryLayout<pid_t>.stride)
    }
}
