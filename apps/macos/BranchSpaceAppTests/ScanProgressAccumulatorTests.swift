import Foundation
import Testing
import BranchSpaceModels
import ScannerCore
@testable import BranchSpaceApp

@Suite("Scan progress accumulator")
struct ScanProgressAccumulatorTests {
    private let root = URL(fileURLWithPath: "/tmp/accumulator-fixture", isDirectory: true)

    @Test("yields every recorded project in order across multiple drains")
    func losslessAndOrdered() {
        let accumulator = ScanProgressAccumulator()
        let projects = (1...5).map { Fixtures.project("p\($0)", under: root) }

        accumulator.record(Fixtures.progress(latest: projects[0], measured: 1))
        accumulator.record(Fixtures.progress(latest: projects[1], measured: 2))
        let first = accumulator.drain(after: 0)
        #expect(first.projects == [projects[0], projects[1]])
        #expect(first.progress?.measuredProjects == 2)

        accumulator.record(Fixtures.progress(latest: projects[2], measured: 3))
        accumulator.record(Fixtures.progress(latest: projects[3], measured: 4))
        accumulator.record(Fixtures.progress(latest: projects[4], measured: 5))
        let second = accumulator.drain(after: first.sequence)
        #expect(second.projects == [projects[2], projects[3], projects[4]])
        #expect(second.progress?.measuredProjects == 5)
        #expect(second.sequence > first.sequence)
    }

    @Test("an event that repeats the last measured project doesn't add it twice")
    func repeatedLatestProjectIsRecordedOnce() {
        let accumulator = ScanProgressAccumulator()
        let project = Fixtures.project("only", under: root)
        accumulator.record(Fixtures.progress(latest: project, measured: 1))
        accumulator.record(Fixtures.progress(latest: project, measured: 1))
        #expect(accumulator.drain(after: 0).projects == [project])
    }

    @Test("stale sequences are ignored: counters are only returned when newer than what the caller applied")
    func staleSequencesAreIgnored() {
        let accumulator = ScanProgressAccumulator()
        accumulator.record(Fixtures.progress(latest: nil, measured: 1))
        accumulator.record(Fixtures.progress(latest: nil, measured: 2))
        let drained = accumulator.drain(after: 0)
        #expect(drained.progress?.measuredProjects == 2)

        // Nothing new since the caller applied `drained.sequence`.
        let again = accumulator.drain(after: drained.sequence)
        #expect(again.progress == nil)
        #expect(again.projects.isEmpty)

        // A caller that already applied a newer sequence never gets older counters back.
        accumulator.record(Fixtures.progress(latest: nil, measured: 3))
        #expect(accumulator.drain(after: drained.sequence + 10).progress == nil)
    }

    @Test("records from a background producer arrive complete and in order")
    func backgroundProducerOrder() async {
        let accumulator = ScanProgressAccumulator()
        let projects = (1...500).map { Fixtures.project("p\($0)", under: root) }
        let producer = Task.detached {
            for (index, project) in projects.enumerated() {
                accumulator.record(Fixtures.progress(latest: project, measured: index + 1, total: 500))
            }
        }
        var collected: [ProjectRecord] = []
        var sequence = 0
        while collected.count < projects.count {
            let drain = accumulator.drain(after: sequence)
            collected += drain.projects
            sequence = max(sequence, drain.sequence)
            await Task.yield()
        }
        await producer.value
        #expect(collected.map(\.id) == projects.map(\.id))
    }
}
