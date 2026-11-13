import Foundation
import BranchSpaceModels
import DeveloperData

/// What My Mac's map shows beyond the breakdown itself: the biggest things inside each kind, and where past cleanups
/// sit on the free-space chart. Pure, so it's tested without a disk.
enum MacMap {
    /// The ring's id for free space (the kinds use their raw values).
    static let freeID = "free"

    struct Contributor: Identifiable, Equatable {
        var id: String { url?.path ?? name }
        let name: String
        let bytes: UInt64
        var url: URL?
    }

    /// The biggest measured things inside one kind, biggest first. Empty when nothing measured says (macOS & other).
    static func contributors(of kind: DiskBreakdown.Kind, map: DiskMap, measurements: [DevDataMeasurement],
                             inventory: AppInventory?, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                             limit: Int = 4) -> [Contributor] {
        let homePath = home.standardizedFileURL.path
        let library = homePath + "/Library"
        func inside(_ path: String, _ base: String) -> Bool { path == base || path.hasPrefix(base + "/") }
        func nodes(_ paths: [String]) -> [Contributor] {
            paths.compactMap { map.node(at: $0) }.map { Contributor(name: $0.name, bytes: $0.bytes, url: $0.url) }
        }
        func children(_ path: String, excluding: Set<String> = []) -> [Contributor] {
            (map.node(at: path)?.children ?? [])
                .filter { !excluding.contains($0.name) }
                .map { Contributor(name: $0.name, bytes: $0.bytes, url: $0.url) }
        }

        let all: [Contributor]
        switch kind {
        case .rebuildable:
            let finds = map.generated.filter { inside($0.path, homePath) && !inside($0.path, library) }
            all = Dictionary(grouping: finds, by: \.ruleName)
                .map { Contributor(name: $0.key, bytes: $0.value.reduce(0) { $0 + $1.bytes }) }
        case .developer:
            all = measurements.map { Contributor(name: $0.target.name, bytes: $0.onDiskBytes, url: $0.locations.first) }
        case .apps:
            all = inventory.map { $0.apps.map { Contributor(name: $0.name, bytes: $0.bundleBytes, url: $0.url) } }
                ?? children("/Applications")
        case .appData:
            all = inventory.map { $0.apps.map { Contributor(name: $0.name, bytes: $0.dataBytes, url: $0.url) } }
                ?? children(library)
        case .documents:
            all = children(homePath, excluding: ["Library", "Music", "Movies", "Pictures", ".Trash", "Applications"])
        case .media:
            all = nodes(["Music", "Movies", "Pictures"].map { homePath + "/" + $0 })
        case .trash:
            all = children(homePath + "/.Trash")
        case .systemTools:
            all = nodes(["/opt/homebrew", "/usr/local", "/Library"])
        case .other:
            all = []
        }
        return Array(all.filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes }.prefix(limit))
    }

    /// One dot per day something was cleaned, on that day's free-space sample. Days without a sample get no dot (the
    /// chart never invents a value). A day with a Clean Up summary receipt counts only those, so nothing counts twice.
    static func cleanupMarkers(_ receipts: [CleanupReceipt], free: [TrendPoint], calendar: Calendar = .current) -> [TrendMarker] {
        let done = receipts.filter { [.completed, .partial, .emptied].contains($0.status) }
        let samples = Dictionary(free.map { (calendar.startOfDay(for: $0.date), $0.value) }, uniquingKeysWith: { _, last in last })
        return Dictionary(grouping: done) { calendar.startOfDay(for: $0.createdAt) }
            .compactMap { day, receipts -> TrendMarker? in
                guard let value = samples[day] else { return nil }
                let summaries = receipts.filter { $0.projectID.hasPrefix("cleanup:") }
                let bytes = (summaries.isEmpty ? receipts : summaries).reduce(UInt64(0)) { $0 + $1.estimatedBytes }
                return TrendMarker(date: day, value: value, label: "Cleaned \(branchSpaceFormatBytes(bytes)) on \(day.formatted(.dateTime.month().day()))")
            }
            .sorted { $0.date < $1.date }
    }
}

extension DiskBreakdown.Kind {
    /// The chip label under the ring.
    var shortLabel: String {
        switch self {
        case .rebuildable: "Builds"
        case .developer: "Dev tools"
        case .apps: "Apps"
        case .appData: "App data"
        case .documents: "Docs"
        case .media: "Media"
        case .trash: "Trash"
        case .systemTools: "Homebrew"
        case .other: "macOS"
        }
    }

    var symbol: String {
        switch self {
        case .rebuildable: "hammer.fill"
        case .developer: "wrench.and.screwdriver.fill"
        case .apps: "square.grid.2x2.fill"
        case .appData: "tray.full.fill"
        case .documents: "doc.fill"
        case .media: "music.note"
        case .trash: "trash.fill"
        case .systemTools: "shippingbox.fill"
        case .other: "desktopcomputer"
        }
    }
}
