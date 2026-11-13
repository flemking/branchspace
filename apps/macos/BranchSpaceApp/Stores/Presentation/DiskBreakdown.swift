import Foundation
import DeveloperData

/// Where the used space on the disk goes, in a few kinds a person recognizes, each counted once. Whatever the walk
/// can't see (macOS itself, other users, purgeable space, snapshots) is "macOS & other".
struct DiskBreakdown: Equatable {
    enum Kind: String, CaseIterable {
        case rebuildable, developer, apps, appData, documents, media, trash, systemTools, other

        var label: String {
            switch self {
            case .rebuildable: "Rebuildable project data"
            case .developer: "Developer tools & caches"
            case .apps: "Apps"
            case .appData: "App data"
            case .documents: "Documents & files"
            case .media: "Music, photos & video"
            case .trash: "Trash"
            case .systemTools: "Homebrew & shared libraries"
            case .other: "macOS & other"
            }
        }
    }

    struct Part: Identifiable, Equatable {
        var id: String { kind.rawValue }
        let kind: Kind
        let bytes: UInt64
    }

    let parts: [Part]
    let usedBytes: UInt64

    func bytes(of kind: Kind) -> UInt64 { parts.first { $0.kind == kind }?.bytes ?? 0 }

    static func make(map: DiskMap, measurements: [DevDataMeasurement], usedBytes: UInt64,
                     home: URL = FileManager.default.homeDirectoryForCurrentUser) -> DiskBreakdown {
        let homePath = home.standardizedFileURL.path
        let library = homePath + "/Library"
        func node(_ path: String) -> UInt64 { map.node(at: path)?.bytes ?? 0 }
        func inside(_ path: String, _ base: String) -> Bool { path == base || path.hasPrefix(base + "/") }

        // Developer data: probes (Docker, simulator runtimes) live outside the walk; folder targets inside it.
        var developerInLibrary: UInt64 = 0
        var developerInHome: UInt64 = 0
        var developerOutside: UInt64 = 0
        for measurement in measurements {
            if measurement.target.probe != nil { developerOutside += measurement.onDiskBytes; continue }
            let path = measurement.locations.first?.standardizedFileURL.path ?? ""
            if inside(path, library) { developerInLibrary += measurement.onDiskBytes } else if inside(path, homePath) { developerInHome += measurement.onDiskBytes }
        }
        let generated = map.generated.filter { inside($0.path, homePath) && !inside($0.path, library) }.reduce(UInt64(0)) { $0 + $1.bytes }
        let homeBytes = node(homePath)
        let libraryBytes = node(library)
        let media = ["Music", "Movies", "Pictures"].reduce(UInt64(0)) { $0 + node(homePath + "/" + $1) }
        let trash = node(homePath + "/.Trash")
        let apps = node("/Applications") + node(homePath + "/Applications")
        let systemTools = node("/opt/homebrew") + node("/usr/local") + node("/Library")

        let appData = libraryBytes > developerInLibrary ? libraryBytes - developerInLibrary : 0
        let homeOther = homeBytes.subtractingClamped(libraryBytes + developerInHome + generated + media + trash + node(homePath + "/Applications"))
        var parts: [Part] = [
            Part(kind: .rebuildable, bytes: generated),
            Part(kind: .developer, bytes: developerInLibrary + developerInHome + developerOutside),
            Part(kind: .apps, bytes: apps),
            Part(kind: .appData, bytes: appData),
            Part(kind: .documents, bytes: homeOther),
            Part(kind: .media, bytes: media),
            Part(kind: .trash, bytes: trash),
            Part(kind: .systemTools, bytes: systemTools)
        ]
        let counted = parts.reduce(UInt64(0)) { $0 + $1.bytes }
        parts.append(Part(kind: .other, bytes: usedBytes.subtractingClamped(counted)))
        return DiskBreakdown(parts: parts, usedBytes: usedBytes)
    }
}

extension UInt64 {
    func subtractingClamped(_ other: UInt64) -> UInt64 { self > other ? self - other : 0 }
}
