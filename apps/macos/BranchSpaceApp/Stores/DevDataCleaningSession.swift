import Foundation
import Observation
import BranchSpaceModels
import DeveloperData

/// One Developer Data cleanup with a tool's own commands: reviewed first, run with its log in view, recorded in a
/// receipt, and measured afterwards so the figure shown is what actually came back.
@MainActor
@Observable
final class DevDataCleaningSession: Identifiable {
    enum State: Equatable {
        /// Waiting for confirmation. `blockingReason` is set when something in use would stop it.
        case review(blockingReason: String?)
        case running
        case finished(freedBytes: UInt64)
        case failed(String)
    }

    let id = UUID()
    let measurement: DevDataMeasurement
    let level: DevDataCleanLevel
    let commands: [ToolCommand]
    private(set) var state: State
    private(set) var log = ""

    private let cleaner: DevDataCleaner
    private let history: ReceiptWriting
    private let onFinished: @MainActor (DevDataCleaningSession) -> Void

    init?(
        measurement: DevDataMeasurement,
        level: DevDataCleanLevel,
        cleaner: DevDataCleaner = DevDataCleaner(),
        history: ReceiptWriting,
        onFinished: @escaping @MainActor (DevDataCleaningSession) -> Void
    ) {
        guard let commands = measurement.target.cleaning.commands(for: level) else { return nil }
        self.measurement = measurement
        self.level = level
        self.commands = commands
        self.cleaner = cleaner
        self.history = history
        self.onFinished = onFinished
        state = .review(blockingReason: cleaner.blockingReason(for: measurement.target, locations: measurement.locations))
    }

    var target: DevDataTarget { measurement.target }
    var isRunning: Bool { state == .running }

    /// Checks again whether something in use blocks it (the user may have quit the app since).
    func recheck() {
        guard case .review = state else { return }
        state = .review(blockingReason: cleaner.blockingReason(for: target, locations: measurement.locations))
    }

    func run() {
        guard case .review(nil) = state else { return }
        state = .running
        log = ""
        Task { @MainActor [weak self] in await self?.perform() }
    }

    private func perform() async {
        let receiptID = UUID().uuidString
        let display = commands.map(\.display).joined(separator: " && ")
        let planned = CleanupReceipt(
            id: receiptID, projectID: "devdata:\(target.id)", mode: .toolCommand, createdAt: Date(),
            paths: measurement.locations.map(\.path), estimatedBytes: 0, status: .planned, wakeCommand: nil,
            repositoryName: target.name, command: display
        )
        // The receipt exists before anything changes, so even an interrupted cleanup is on record.
        do {
            try await history.insertPlannedReceipt(planned)
        } catch {
            state = .failed("BranchSpace couldn't record this cleanup, so it didn't run it. \(error.localizedDescription)")
            return
        }

        // A fresh map measurement saves walking the folders twice.
        let before = Date().timeIntervalSince(measurement.measuredAt) < 10 * 60 ? measurement.freeableBytes : nil
        let outcome: DevDataCommandOutcome
        do {
            outcome = try await cleaner.runCommands(for: target, locations: measurement.locations, level: level, bytesBefore: before) { [weak self] text in
                Task { @MainActor in self?.append(text) }
            }
        } catch {
            try? await history.finalizeReceipt(id: receiptID, status: .canceled, paths: [], estimatedBytes: 0)
            state = .failed(error.localizedDescription)
            return
        }

        let result = CandidateResult(
            path: measurement.locations.first?.path ?? target.name,
            outcome: outcome.succeeded ? .removed : .failed(message: outcome.failureReason ?? "It didn't finish.")
        )
        try? await history.appendResult(receiptID: receiptID, ordinal: 0, result: result)
        let status: CleanupStatus = outcome.succeeded ? .completed : (outcome.freedBytes > 0 ? .partial : .failed)
        try? await history.finalizeReceipt(id: receiptID, status: status, paths: measurement.locations.map(\.path), estimatedBytes: outcome.freedBytes)

        state = outcome.succeeded ? .finished(freedBytes: outcome.freedBytes) : .failed(outcome.failureReason ?? "It didn't finish.")
        onFinished(self)
    }

    private func append(_ text: String) {
        log += text
        if log.count > 200_000 { log = String(log.suffix(200_000)) }
    }
}

/// The receipt calls a Developer Data cleanup needs; `HistoryStore` provides them.
@MainActor
protocol ReceiptWriting: AnyObject {
    func insertPlannedReceipt(_ receipt: CleanupReceipt) async throws
    func appendResult(receiptID: String, ordinal: Int, result: CandidateResult) async throws
    func finalizeReceipt(id: String, status: CleanupStatus, paths: [String], estimatedBytes: UInt64) async throws
}

extension HistoryStore: ReceiptWriting {}
