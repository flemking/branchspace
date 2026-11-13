import Foundation
import BranchSpaceModels

/// The Activity filter.
enum ActivityFilter: String, CaseIterable, Identifiable {
    case all
    case completed
    case attention

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All Activity"
        case .completed: return "Completed"
        case .attention: return "Needs Attention"
        }
    }

    func includes(_ receipt: CleanupReceipt) -> Bool {
        switch self {
        case .all: return true
        case .completed: return receipt.status == .completed
        case .attention: return receipt.needsAttention
        }
    }
}

extension CleanupReceipt {
    /// Partial, failed, canceled or still-planned receipts. Completed and put-back ones need nothing.
    var needsAttention: Bool {
        status != .completed && status != .reverted && status != .emptied
    }

    /// Put Back and Show in Trash apply while the receipt has trashed results and hasn't been put back.
    var canPutBack: Bool {
        status != .reverted && status != .emptied && !PutBackOutcome.trashURLs(in: [self]).isEmpty
    }

    /// "repository · branch", from the receipt itself or, for older receipts, the project it names.
    func title(project: ProjectRecord?) -> String {
        let repository = repositoryName ?? project?.repositoryName
        let branch = branchName ?? project?.branchName
        switch (repository, branch) {
        case let (repository?, branch?): return "\(repository) · \(branch)"
        case let (repository?, nil): return repository
        default: return "Project \(projectID.prefix(8))"
        }
    }
}

/// One calendar day of receipts in Activity, newest first.
struct ActivityDaySection: Identifiable, Equatable {
    let id: Date
    let title: String
    let receipts: [CleanupReceipt]
}

enum ReceiptPresentation {
    /// Bytes still recovered: receipts that were put back don't count, their folders are on disk again. Clean Up
    /// summaries don't either: each of their steps has its own receipt, already counted.
    static func recoveredBytes(_ receipts: [CleanupReceipt]) -> UInt64 {
        receipts.filter { $0.status != .reverted && !$0.isCleanUpSummary }.reduce(0) { $0 + $1.estimatedBytes }
    }

    static func attentionCount(_ receipts: [CleanupReceipt]) -> Int {
        receipts.filter(\.needsAttention).count
    }

    /// Receipts that match `filter` and `query`, grouped by day, newest day and newest receipt first.
    static func sections(
        _ receipts: [CleanupReceipt],
        filter: ActivityFilter,
        query: String,
        projects: [String: ProjectRecord],
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> [ActivityDaySection] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matching = receipts.filter { receipt in
            guard filter.includes(receipt) else { return false }
            guard !needle.isEmpty else { return true }
            let haystack = ([receipt.title(project: projects[receipt.projectID])] + receipt.paths).joined(separator: "\n").lowercased()
            return haystack.contains(needle)
        }
        let byDay = Dictionary(grouping: matching) { calendar.startOfDay(for: $0.createdAt) }
        return byDay.keys.sorted(by: >).map { day in
            ActivityDaySection(
                id: day,
                title: dayTitle(day, calendar: calendar, now: now),
                receipts: byDay[day, default: []].sorted { $0.createdAt > $1.createdAt }
            )
        }
    }

    static func dayTitle(_ day: Date, calendar: Calendar, now: Date) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return day.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }
}
