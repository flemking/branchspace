import Foundation
import BranchSpaceModels
import DeveloperData

/// How sure BranchSpace is that something can go, which is how My Mac groups the plan.
enum MacPlanTier: String, CaseIterable, Identifiable {
    /// Rebuilds or downloads again by itself. Nothing of yours is lost.
    case safe
    /// Might hold history, work or files you want: look before it goes.
    case review
    /// Apps you may not use any more, and what removed apps left behind.
    case apps

    var id: String { rawValue }

    var title: String {
        switch self {
        case .safe: "Safe to clean"
        case .review: "Worth a look"
        case .apps: "Apps you may not need"
        }
    }

    var subtitle: String {
        switch self {
        case .safe: "Rebuilds or downloads again by itself. Nothing of yours is lost."
        case .review: "May hold history, work or files you want. Open it and decide."
        case .apps: "Apps you haven't used in a while, leftovers from removed apps, and old installers."
        }
    }

    var symbol: String {
        switch self {
        case .safe: "checkmark.shield"
        case .review: "eye"
        case .apps: "square.grid.2x2"
        }
    }
}

/// What a plan row does when it's chosen. Every action opens a screen that shows exactly what changes first.
enum MacPlanAction: Equatable {
    /// Review the rebuildable folders of scanned projects in Worktrees.
    case worktrees
    /// Start scanning these folders, so their projects' folders can be reviewed.
    case addLocations([URL])
    /// Open a Developer Data target to clean it.
    case cleanDeveloperData(targetID: String)
    /// Show a Developer Data target (shown for information).
    case showDeveloperData(targetID: String)
    case docker
    case openTrash
    case apps(AppsFilter)
    case reveal(URL)
}

/// One row of the plan.
struct MacPlanItem: Identifiable, Equatable {
    let id: String
    let tier: MacPlanTier
    let title: String
    let detail: String
    let bytes: UInt64
    let symbol: String
    /// The most it could give back (a prune keeps what's in use).
    let isUpperBound: Bool
    let action: MacPlanAction
    /// What the button says ("Review", "Clean…", "Show").
    let actionTitle: String
    /// Cleaning it moves it to the Trash, so the space only comes back once the Trash is emptied.
    var movesToTrash = false
    /// Why it can't be cleaned right now ("Google Chrome is open"): it's left out of Clean Up until that's over.
    var blocked: TargetInUse?

    /// Whether Clean Up can run it with the rest. Caches and Docker run their own prunes; apps, leftovers and
    /// installers move to the Trash; idle projects' folders open their review last. Everything else only shows.
    var runsInOneClick: Bool {
        guard blocked == nil else { return false }
        return switch action {
        case .cleanDeveloperData: true
        case .docker: id == "docker-cleanable"
        case .worktrees: id == "projects-idle"
        case .apps: true
        case .addLocations, .showDeveloperData, .openTrash, .reveal: false
        }
    }

    /// Whether its size is what Clean Up is sure to clean. Not a prune's "up to", nor idle projects (their review comes
    /// after, and you decide there).
    var countsInTotal: Bool { runsInOneClick && !isUpperBound && action != .worktrees }

    /// Chosen for Clean Up unless you change it: only what rebuilds by itself.
    var isSelectedByDefault: Bool { tier == .safe && runsInOneClick }
}

/// The whole plan: rows by tier, biggest first.
struct MacPlan: Equatable {
    var items: [MacPlanItem] = []

    func items(in tier: MacPlanTier) -> [MacPlanItem] { items.filter { $0.tier == tier } }
    func bytes(in tier: MacPlanTier) -> UInt64 { items(in: tier).filter { !$0.isUpperBound }.reduce(0) { $0 + $1.bytes } }
    var isEmpty: Bool { items.isEmpty }

    var defaultSelection: Set<String> { Set(items.filter(\.isSelectedByDefault).map(\.id)) }

    /// What Clean Up would run for `selection`, and how much it gives back.
    func selectedItems(_ selection: Set<String>) -> [MacPlanItem] { items.filter { selection.contains($0.id) && $0.runsInOneClick } }
    func selectedBytes(_ selection: Set<String>) -> UInt64 { selectedItems(selection).filter(\.countsInTotal).reduce(0) { $0 + $1.bytes } }
    /// The part of `selectedBytes` that comes back only once the Trash is emptied.
    func selectedTrashBytes(_ selection: Set<String>) -> UInt64 {
        selectedItems(selection).filter { $0.countsInTotal && $0.movesToTrash }.reduce(0) { $0 + $1.bytes }
    }

    /// The figure for safe rows: what they're sure to give back or, when only "up to" sizes are left, "Up to 3 GB", so a
    /// ticked row never reads as nothing. Nil when there's nothing to clean.
    static func figure(_ items: [MacPlanItem]) -> String? {
        let sure = items.filter(\.countsInTotal)
        if !sure.isEmpty { return size(sure) }
        let upTo = items.filter { $0.runsInOneClick && $0.isUpperBound }
        return upTo.isEmpty ? nil : "Up to \(size(upTo))"
    }

    /// The safe rows Clean Up's figure leaves out, each with why, so the figure is never a surprise.
    var notCounted: [String] {
        let safe = items(in: .safe)
        var lines: [String] = []
        let blocked = safe.filter { $0.blocked != nil }
        if !blocked.isEmpty {
            let names = Array(Set(blocked.compactMap { $0.blocked?.name })).sorted()
            lines.append("\(Self.size(blocked)) more once \(names.formatted(.list(type: .and))) \(names.count == 1 ? "isn't" : "aren't") running")
        }
        if let idle = safe.first(where: { $0.action == .worktrees }) { lines.append("\(branchSpaceFormatBytes(idle.bytes)) in idle projects, which you review first") }
        let upTo = safe.filter { $0.isUpperBound && $0.blocked == nil }
        if !upTo.isEmpty {
            lines.append("Up to \(Self.size(upTo)) in \(upTo.map(\.title).formatted(.list(type: .and))): each tool decides what it still needs")
        }
        if let outside = safe.first(where: { $0.id == "projects-outside" }) { lines.append("\(branchSpaceFormatBytes(outside.bytes)) in projects BranchSpace doesn't scan yet") }
        if let trash = safe.first(where: { $0.action == .openTrash }) { lines.append("\(branchSpaceFormatBytes(trash.bytes)) already in the Trash") }
        return lines
    }

    private static func size(_ items: [MacPlanItem]) -> String { branchSpaceFormatBytes(items.reduce(0) { $0 + $1.bytes }) }
}

/// What keeps a Developer Data target from being cleaned right now.
struct TargetInUse: Equatable {
    /// The app or tool ("Google Chrome", "uv").
    let name: String
    /// It's an app with windows, so BranchSpace can ask it to quit. A command-line tool ends by itself.
    let canQuit: Bool

    var reason: String { canQuit ? "\(name) is open" : "\(name) is running, maybe started by another app" }
}

/// What the planner looks at — everything already measured, so building the plan costs nothing.
struct MacPlanInputs {
    var map: DiskMap?
    var inventory: AppInventory?
    var measurements: [DevDataMeasurement] = []
    var docker: DockerInventory?
    var projects: [ProjectRecord] = []
    /// The folders BranchSpace scans for projects.
    var locations: [URL] = []
    /// Apps running right now, by bundle path: never suggested.
    var runningApps: Set<String> = []
    /// Developer Data targets something is using, by id: shown, but left out of Clean Up.
    var inUse: [String: TargetInUse] = [:]
    var home: URL = FileManager.default.homeDirectoryForCurrentUser
    var now = Date()
}

/// Turns everything BranchSpace measured into one plan for the whole Mac. Pure: no I/O, so it's tested without a disk.
enum MacCleanupPlanner {
    static let minimumBytes: UInt64 = 100_000_000
    /// Apps are suggested from this size, when unused for `idleDays`.
    static let appMinimumBytes: UInt64 = 300_000_000
    /// Same 30 days as the Apps page's "Not used 30+ days" and the projects' idle rule.
    static let idleDays = 30
    /// Big hidden folders nothing else explains are pointed out from this size.
    static let folderMinimumBytes: UInt64 = 2_000_000_000

    static func plan(_ inputs: MacPlanInputs) -> MacPlan {
        var items: [MacPlanItem] = []
        items += projectItems(inputs)
        items += developerDataItems(inputs)
        items += dockerItems(inputs)
        items += trashItems(inputs)
        items += folderItems(inputs)
        items += appItems(inputs)
        let order = MacPlanTier.allCases
        return MacPlan(items: items
            .filter { $0.bytes >= minimumBytes }
            .sorted { lhs, rhs in
                lhs.tier == rhs.tier ? lhs.bytes > rhs.bytes : order.firstIndex(of: lhs.tier)! < order.firstIndex(of: rhs.tier)!
            })
    }

    // MARK: - Projects

    static func projectItems(_ inputs: MacPlanInputs) -> [MacPlanItem] {
        var items: [MacPlanItem] = []
        let idle = inputs.projects.filter { ($0.state == .dormant || $0.state == .recent) && $0.reclaimableBytes > 0 }
        let idleBytes = idle.reduce(UInt64(0)) { $0 + $1.reclaimableBytes }
        if idleBytes > 0 {
            items.append(MacPlanItem(
                id: "projects-idle", tier: .safe,
                title: "Rebuildable folders in \(idle.count) idle project\(idle.count == 1 ? "" : "s")",
                detail: "node_modules, builds and caches in projects you haven't touched lately. They move to the Trash after a Git check, with Put Back.",
                bytes: idleBytes, symbol: "arrow.triangle.branch", isUpperBound: false, action: .worktrees, actionTitle: "Review"))
        }
        let active = inputs.projects.filter { $0.state == .active && $0.reclaimableBytes > 0 }
        let activeBytes = active.reduce(UInt64(0)) { $0 + $1.reclaimableBytes }
        if activeBytes > 0 {
            items.append(MacPlanItem(
                id: "projects-active", tier: .review,
                title: "Rebuildable folders in \(active.count) project\(active.count == 1 ? "" : "s") you're working on",
                detail: "They come back with the next install or build, which will be slower.",
                bytes: activeBytes, symbol: "bolt", isUpperBound: false, action: .worktrees, actionTitle: "Review"))
        }

        // Projects outside the scanned folders: found on the disk walk, cleaned only once their folder is scanned.
        if let map = inputs.map {
            let scanned = inputs.locations.map { $0.standardizedFileURL.path + "/" }
            let outside = map.generated.filter { find in !scanned.contains { (find.path + "/").hasPrefix($0) } }
            let folders = projectFolders(for: outside, home: inputs.home)
            let bytes = outside.reduce(UInt64(0)) { $0 + $1.bytes }
            if bytes > 0, !folders.isEmpty {
                let projects = Set(outside.map(\.projectPath)).count
                let listed = folders.prefix(4).map { "\(branchSpaceCompactPath($0.url)) (\(branchSpaceFormatBytes($0.bytes)))" }
                let more = folders.count > 4 ? ", and \(folders.count - 4) more" : ""
                items.append(MacPlanItem(
                    id: "projects-outside", tier: .safe,
                    title: "node_modules and builds in \(projects) project\(projects == 1 ? "" : "s") BranchSpace doesn't scan yet",
                    detail: "In \(listed.joined(separator: ", "))\(more). Scan these folders to review them project by project.",
                    bytes: bytes, symbol: "folder.badge.plus", isUpperBound: false,
                    action: .addLocations(folders.map(\.url)), actionTitle: "Scan Folders"))
            }
        }
        return items
    }

    /// The folders to scan for these finds: the folder two levels below home that holds them (~/Documents/GitHub), or
    /// one level (~/Development) when several of its sub-folders hold projects. Outside home, the project itself.
    static func projectFolders(for finds: [GeneratedFolderFind], home: URL) -> [(url: URL, bytes: UInt64)] {
        let homePath = home.standardizedFileURL.path
        let keepDeep: Set<String> = ["Documents", "Desktop", "Downloads", "Library", ".config", ".codex", "Projects"]
        var groups: [String: UInt64] = [:]
        for find in finds {
            guard find.path.hasPrefix(homePath + "/") else {
                groups[find.projectPath, default: 0] += find.bytes
                continue
            }
            let parts = find.path.dropFirst(homePath.count + 1).split(separator: "/").map(String.init)
            // The project folder is the find's parent; never group above it.
            let projectDepth = parts.count - 1
            let depth = min(2, max(1, projectDepth))
            groups[homePath + "/" + parts.prefix(depth).joined(separator: "/"), default: 0] += find.bytes
        }
        // Collapse sibling groups into their parent when the parent is an ordinary projects folder.
        var collapsed: [String: UInt64] = [:]
        let byParent = Dictionary(grouping: groups.keys) { ($0 as NSString).deletingLastPathComponent }
        for (parent, keys) in byParent {
            let name = (parent as NSString).lastPathComponent
            if keys.count >= 2, parent != homePath, parent.hasPrefix(homePath + "/"), !keepDeep.contains(name) {
                collapsed[parent, default: 0] += keys.reduce(0) { $0 + groups[$1]! }
            } else {
                for key in keys { collapsed[key, default: 0] += groups[key]! }
            }
        }
        return collapsed.map { (URL(fileURLWithPath: $0.key, isDirectory: true), $0.value) }.sorted { $0.1 > $1.1 }
    }

    // MARK: - Developer data

    /// Folders another app runs from and manages itself: shown in Developer Data, but nothing to decide about here.
    static let managedByTheirApp: Set<String> = ["claude-desktop-vm", "claude-agent-sessions", "codex-runtimes"]
    /// Folders shown only for information are worth a look from this size.
    static let informationalMinimumBytes: UInt64 = 1_000_000_000

    static func developerDataItems(_ inputs: MacPlanInputs) -> [MacPlanItem] {
        inputs.measurements.compactMap { measurement in
            let target = measurement.target
            guard target.probe != .docker, !managedByTheirApp.contains(target.id) else { return nil }
            if target.cleaning == .informational {
                guard measurement.onDiskBytes >= informationalMinimumBytes else { return nil }
                return MacPlanItem(
                    id: "devdata-\(target.id)", tier: .review, title: target.name, detail: target.summary + " " + target.whySafe,
                    bytes: measurement.onDiskBytes, symbol: target.category.symbol, isUpperBound: false,
                    action: .showDeveloperData(targetID: target.id), actionTitle: "Show")
            }
            var item = MacPlanItem(
                id: "devdata-\(target.id)", tier: .safe, title: target.name, detail: target.whySafe,
                bytes: measurement.oneClickBytes, symbol: target.category.symbol, isUpperBound: measurement.oneClickIsUpperBound,
                action: .cleanDeveloperData(targetID: target.id), actionTitle: "Clean…", blocked: inputs.inUse[target.id])
            if case .trash = target.cleaning { item.movesToTrash = true }
            return item
        }
    }

    // MARK: - Docker

    static func dockerItems(_ inputs: MacPlanInputs) -> [MacPlanItem] {
        guard let docker = inputs.docker else { return [] }
        var items: [MacPlanItem] = []
        let cleanable = docker.buildCache.reclaimableBytes + docker.unusedImageBytes
        if cleanable > 0 {
            items.append(MacPlanItem(
                id: "docker-cleanable", tier: .safe, title: "Docker build cache and unused images",
                detail: "Cache no build uses and images no container uses. Containers and volumes are never touched.",
                bytes: cleanable, symbol: "shippingbox", isUpperBound: false, action: .docker, actionTitle: "Review"))
        }
        let volumes = docker.volumes.filter { !$0.isInUse }
        let volumeBytes = volumes.reduce(UInt64(0)) { $0 + $1.sizeBytes }
        if volumeBytes > 0 {
            items.append(MacPlanItem(
                id: "docker-volumes", tier: .review, title: "\(volumes.count) Docker volume\(volumes.count == 1 ? "" : "s") no container uses",
                detail: "Volumes hold databases and uploads, so none is ticked for you. Tick one you're sure about on the Docker page.",
                bytes: volumeBytes, symbol: "cylinder.split.1x2", isUpperBound: false, action: .docker, actionTitle: "Show"))
        }
        return items
    }

    // MARK: - Trash and big folders

    static func trashItems(_ inputs: MacPlanInputs) -> [MacPlanItem] {
        let trash = inputs.home.appendingPathComponent(".Trash").standardizedFileURL.path
        guard let node = inputs.map?.node(at: trash), node.bytes > 0 else { return [] }
        return [MacPlanItem(
            id: "trash", tier: .safe, title: "The Trash",
            detail: "What's in the Trash still takes space until it's emptied. Check it, then Empty Trash in Finder.",
            bytes: node.bytes, symbol: "trash", isUpperBound: false, action: .openTrash, actionTitle: "Open Trash")]
    }

    /// Big folders in your home that nothing else in the plan explains: worth knowing where they are.
    static func folderItems(_ inputs: MacPlanInputs) -> [MacPlanItem] {
        guard let map = inputs.map, let home = map.node(at: inputs.home.standardizedFileURL.path) else { return [] }
        let covered = coveredPaths(inputs)
        var items: [MacPlanItem] = []
        for child in home.children where child.bytes >= folderMinimumBytes {
            let path = child.path
            guard !["Library", ".Trash"].contains(child.name), !covered.contains(path) else { continue }
            // What other rows already count inside it: rebuildable folders, Developer Data targets, scanned projects.
            let generatedInside = map.generated.filter { $0.path.hasPrefix(path + "/") }.reduce(UInt64(0)) { $0 + $1.bytes }
            let projectsInside = inputs.projects.filter { $0.path.standardizedFileURL.path.hasPrefix(path + "/") }
                .reduce(UInt64(0)) { $0 + $1.reclaimableBytes }
            let accounted = generatedInside + projectsInside + coveredBytes(of: path, inputs)
            let remaining = child.bytes > accounted ? child.bytes - accounted : 0
            guard remaining >= folderMinimumBytes else { continue }
            let biggest = child.children.prefix(3).map { "\($0.name) \(branchSpaceFormatBytes($0.bytes))" }.joined(separator: ", ")
            let kind = folderKind(child.name)
            items.append(MacPlanItem(
                id: "folder-\(path)", tier: .review, title: "\(kind.title) — \(branchSpaceCompactPath(child.url))",
                detail: (biggest.isEmpty ? "" : "Largest inside: \(biggest). ") + kind.detail,
                bytes: remaining, symbol: kind.symbol, isUpperBound: false, action: .reveal(child.url), actionTitle: "Show in Finder"))
        }
        return items
    }

    static func folderKind(_ name: String) -> (title: String, detail: String, symbol: String) {
        switch name {
        case "Downloads": ("Downloads", "Old downloads, videos and archives add up.", "arrow.down.circle")
        case "Music", "Movies", "Pictures": (name, "Your media. Move what you don't need nearby to an external drive.", "photo.on.rectangle")
        case "Documents", "Desktop": (name, "Your files, besides the projects BranchSpace already counted.", "doc")
        default: (name.hasPrefix(".") ? "Hidden folder \(name)" : name,
                  name.hasPrefix(".") ? "A tool keeps data here. Check what it is before deleting anything." : "Check what's inside.",
                  name.hasPrefix(".") ? "eye.slash" : "folder")
        }
    }

    /// Paths the other rows already account for: Developer Data targets and app data.
    static func coveredPaths(_ inputs: MacPlanInputs) -> [String] {
        inputs.measurements.flatMap { $0.locations.map(\.standardizedFileURL.path) }
            + (inputs.inventory?.apps.flatMap { $0.dataLocations.map(\.url.standardizedFileURL.path) } ?? [])
    }

    static func coveredBytes(of path: String, _ inputs: MacPlanInputs) -> UInt64 {
        inputs.measurements
            .filter { $0.locations.contains { $0.standardizedFileURL.path.hasPrefix(path + "/") || $0.standardizedFileURL.path == path } }
            .reduce(0) { $0 + $1.onDiskBytes }
    }

    // MARK: - Apps

    static func appItems(_ inputs: MacPlanInputs) -> [MacPlanItem] {
        guard let inventory = inputs.inventory else { return [] }
        var items: [MacPlanItem] = []
        if inventory.leftoverBytes > 0 {
            let names = inventory.leftovers.prefix(3).map(\.name).joined(separator: ", ")
            items.append(MacPlanItem(
                id: "apps-leftovers", tier: .apps,
                title: "Data left by \(inventory.leftovers.count) app\(inventory.leftovers.count == 1 ? "" : "s") that aren't installed",
                detail: "Folders in your Library no installed app claims, like \(names). Check each one; they move to the Trash, with Put Back.",
                bytes: inventory.leftoverBytes, symbol: "questionmark.folder", isUpperBound: false, action: .apps(.leftovers), actionTitle: "Review", movesToTrash: true))
        }
        if inventory.installerBytes > 0 {
            items.append(MacPlanItem(
                id: "apps-installers", tier: .apps,
                title: "\(inventory.installers.count) installer\(inventory.installers.count == 1 ? "" : "s") in Downloads",
                detail: "Disk images and packages you already installed from. They move to the Trash, with Put Back.",
                bytes: inventory.installerBytes, symbol: "opticaldiscdrive", isUpperBound: false, action: .apps(.installers), actionTitle: "Review", movesToTrash: true))
        }
        for app in unusedApps(inputs) {
            let idle = app.idleDays(now: inputs.now)
            let when = idle.map { "Last used \($0) days ago" + (app.lastUsedIsEstimate ? " (by its data)" : "") } ?? "Never seen in use"
            items.append(MacPlanItem(
                id: "app-\(app.id)", tier: .apps, title: app.name,
                detail: "\(when). App \(branchSpaceFormatBytes(app.bundleBytes)), its data \(branchSpaceFormatBytes(app.dataBytes)).",
                bytes: app.totalBytes, symbol: "app.dashed", isUpperBound: false, action: .apps(.app(app.id)), actionTitle: "Review", movesToTrash: true))
        }
        return items
    }

    /// Big apps that aren't running and haven't been used in `idleDays`, biggest first.
    static func unusedApps(_ inputs: MacPlanInputs) -> [InstalledApp] {
        guard let inventory = inputs.inventory else { return [] }
        return inventory.apps
            .filter { app in
                guard app.totalBytes >= appMinimumBytes, !inputs.runningApps.contains(app.url.path) else { return false }
                // Same rule as the Apps page: Apple's own apps outside the App Store are part of macOS, never offered.
                guard !app.isApple || app.isAppStore else { return false }
                guard let idle = app.idleDays(now: inputs.now) else { return true }
                return idle >= idleDays
            }
            .prefix(10)
            .map { $0 }
    }
}
