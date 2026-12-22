import Foundation
import Testing
import BranchSpaceModels
import BranchSpacePersistence
import SafetyEngine
import DeveloperData
import ProServices
import UserNotifications
@testable import BranchSpaceApp

// MARK: - Helpers

private func measurement(_ id: String, freeable: UInt64, keepInUse: UInt64? = nil, items: [DevDataItem] = []) throws -> DevDataMeasurement {
    let target = try #require(DevDataCatalog.target(id: id))
    return DevDataMeasurement(target: target, locations: [], onDiskBytes: freeable, freeableBytes: freeable, isPartial: false, measuredAt: Date(),
                              items: items, keepInUseBytes: keepInUse)
}

private func project(_ name: String, state: ProjectState, reclaimable: UInt64) -> ProjectRecord {
    ProjectRecord(
        id: name, repositoryName: name, branchName: "main", path: URL(fileURLWithPath: "/tmp/\(name)"), packageManager: .npm,
        lastSourceActivity: Date(), state: state, totalBytes: reclaimable * 2, reclaimableBytes: reclaimable
    )
}

private let gigabyte: UInt64 = 1_000_000_000

/// Docker's output for two unused images (one untagged, 1.19 GB; one 400 MB), one used, and some build cache.
private let dockerSample = """
{"Images":[
  {"Containers":"1","CreatedAt":"2026-09-24 21:38:31 +0100 WAT","CreatedSince":"48 minutes ago","ID":"sha256:aaaa1111bbbb2222","Repository":"web","SharedSize":"55.45MB","Size":"81.1MB","Tag":"latest","UniqueSize":"25.68MB"},
  {"Containers":"0","CreatedAt":"2026-08-01 10:00:00 +0000 UTC","CreatedSince":"7 weeks ago","ID":"sha256:cccc3333dddd4444","Repository":"<none>","SharedSize":"10MB","Size":"1.2GB","Tag":"<none>","UniqueSize":"1.19GB"},
  {"Containers":"0","CreatedAt":"2026-08-02 10:00:00 +0000 UTC","CreatedSince":"7 weeks ago","ID":"sha256:eeee5555ffff6666","Repository":"postgres","SharedSize":"0B","Size":"400MB","Tag":"16","UniqueSize":"400MB"}
],
"Containers":[{"ID":"88fc","Image":"web","Names":"web-1","Size":"254kB","State":"running","Status":"Up 47 minutes"}],
"Volumes":[{"Links":"1","Name":"pgdata","Size":"300MB"}],
"BuildCache":[{"ID":"a","InUse":"false","Shared":"false","Size":"136MB"},
              {"ID":"b","InUse":"true","Shared":"false","Size":"50MB"}]}
"""

// MARK: - Planner

@Suite("Free space now: what's suggested")
struct ReliefPlannerTests {
    @Test("caches that can be pruned, big enough, become rows; the rest don't")
    func prunes() throws {
        let plan = ReliefPlanner.plan(ReliefInputs(measurements: [
            try measurement("uv", freeable: 14 * gigabyte),
            try measurement("npm", freeable: 50_000_000),          // too small
            try measurement("yarn", freeable: 3 * gigabyte),       // no prune command, never automatic
            try measurement("pnpm", freeable: 2 * gigabyte)
        ]))
        let prunes = plan.filter { if case .prune = $0.kind { true } else { false } }
        #expect(prunes.map(\.id) == ["prune-uv", "prune-pnpm"])
        #expect(prunes.allSatisfy { $0.isUpperBound && $0.isPermanent && $0.runsInBatch })
        #expect(plan.contains { $0.id == "look-yarn" }, "Yarn is worth a look, not a batch item")
        #expect(plan.first { $0.id == "look-yarn" }?.runsInBatch == false)
    }

    @Test("Docker shows unused build cache and unused images by count and size, never by name")
    func docker() throws {
        let inventory = try #require(DockerInventory.parse(dockerSample))
        let plan = ReliefPlanner.plan(ReliefInputs(docker: inventory))
        let images = try #require(plan.first { $0.id == "docker-images" })
        #expect(images.title == "2 unused Docker images")
        #expect(images.bytes == inventory.unusedImageBytes)
        #expect(plan.contains { $0.id == "docker-build-cache" })
        let everything = plan.map { $0.title + " " + $0.detail }.joined()
        #expect(!everything.contains("postgres") && !everything.contains("web"), "image names are never shown")
    }

    @Test("idle projects are one row; active ones only appear when the disk is critical")
    func folders() {
        let projects = [
            project("old-one", state: .dormant, reclaimable: 3 * gigabyte),
            project("old-two", state: .recent, reclaimable: 2 * gigabyte),
            project("working", state: .active, reclaimable: 18 * gigabyte),
            project("tiny-active", state: .active, reclaimable: 200_000_000)
        ]
        let low = ReliefPlanner.plan(ReliefInputs(projects: projects, level: .low))
        #expect(low.map(\.id) == ["folders-idle"])
        #expect(low.first?.bytes == 5 * gigabyte)
        #expect(low.first?.needsReview == true && low.first?.isPermanent == false)

        let critical = ReliefPlanner.plan(ReliefInputs(projects: projects, level: .critical))
        #expect(critical.map(\.id) == ["folders-active-working", "folders-idle"], "biggest first")
        #expect(critical.first?.caution == "The next build or install will be slower.")
    }

    @Test("emptying the Trash is offered when cleanups left something there")
    func trash() {
        let plan = ReliefPlanner.plan(ReliefInputs(trashedBytes: 15 * gigabyte))
        #expect(plan.map(\.id) == ["empty-trash"])
        #expect(plan.first?.caution?.contains("Put Back") == true)
        #expect(ReliefPlanner.plan(ReliefInputs(trashedBytes: 10_000)).isEmpty)
    }

    @Test("everything is ranked by size, with information last")
    func ranking() throws {
        let plan = ReliefPlanner.plan(ReliefInputs(
            measurements: [try measurement("uv", freeable: 1 * gigabyte), try measurement("yarn", freeable: 40 * gigabyte)],
            projects: [project("idle", state: .dormant, reclaimable: 9 * gigabyte)],
            trashedBytes: 4 * gigabyte
        ))
        #expect(plan.map(\.id) == ["folders-idle", "empty-trash", "prune-uv", "look-yarn"])
    }

    @Test("the default selection keeps Put Back: it never includes emptying the Trash")
    func defaultSelection() throws {
        let plan = ReliefPlanner.plan(ReliefInputs(
            measurements: [try measurement("uv", freeable: 2 * gigabyte)],
            projects: [project("idle", state: .dormant, reclaimable: 9 * gigabyte)],
            trashedBytes: 4 * gigabyte
        ))
        let selection = ReliefPlanner.defaultSelection(plan)
        #expect(selection == ["prune-uv"], "folders are reviewed separately; the Trash is the user's call")
        #expect(ReliefPlanner.selectedBytes(plan, selection: selection) == 0, "uv decides what it keeps, so its size is never promised")
        #expect(ReliefPlanner.selectedBytes(plan, selection: ["prune-uv", "empty-trash", "folders-idle"]) == 4 * gigabyte)
    }

    @Test("big folders BranchSpace won't clean are still pointed out, after everything it can do")
    func informationalFolders() throws {
        let plan = ReliefPlanner.plan(ReliefInputs(
            measurements: [
                try measurement("gemini", freeable: 16 * gigabyte),
                try measurement("hermes", freeable: 14 * gigabyte),
                try measurement("claude-desktop-vm", freeable: 12 * gigabyte),
                try measurement("uv", freeable: 1 * gigabyte)
            ]
        ))
        #expect(plan.map(\.id) == ["prune-uv", "look-gemini", "look-hermes", "look-claude-desktop-vm"])
        let owned = plan.filter { $0.id.hasPrefix("look-") }
        #expect(owned.allSatisfy { !$0.runsInBatch && !$0.isUpperBound })
        #expect(owned.allSatisfy { $0.detail.contains("won't clean it") })
        // Below 5 GB an informational folder isn't worth a row.
        #expect(ReliefPlanner.plan(ReliefInputs(measurements: [try measurement("gemini", freeable: 3 * gigabyte)])).isEmpty)
    }

    @Test("swap is information, and a restart returns it")
    func swap() {
        let memory = SystemMemorySnapshot(
            swapUsedBytes: 3 * gigabyte, swapFileBytes: 3 * gigabyte, swapFileCount: 3, sleepImageBytes: 0,
            physicalMemoryBytes: 16 * gigabyte, pressure: .normal, topApps: []
        )
        let plan = ReliefPlanner.plan(ReliefInputs(memory: memory))
        #expect(plan.map(\.id) == ["restart"])
        #expect(plan.first?.runsInBatch == false)
    }
}

// MARK: - Auto prune

@MainActor
@Suite("Automatic prunes")
struct AutoPrunerTests {
    private func candidates() -> [ReliefCandidate] {
        [
            ReliefCandidate(id: "uv", name: "uv cache", freeableBytes: 5 * gigabyte, isAutomatable: true),
            ReliefCandidate(id: "yarn", name: "Yarn cache", freeableBytes: 5 * gigabyte, isAutomatable: false),
            ReliefCandidate(id: "go", name: "Go caches", freeableBytes: 10_000_000, isAutomatable: true),
            ReliefCandidate(id: "npm", name: "npm cache", freeableBytes: 2 * gigabyte, isAutomatable: true)
        ]
    }

    @Test("only automatable targets that are big enough run")
    func eligibility() {
        let temporary = TemporaryDefaults()
        defer { temporary.remove() }
        let pruner = AutoPruner(defaults: temporary.defaults)
        #expect(pruner.eligible(candidates()).map(\.id) == ["uv", "npm"])
    }

    @Test("results are recorded, a blocked tool is skipped, and a target isn't repeated within six hours")
    func runsAndRateLimits() async {
        let temporary = TemporaryDefaults()
        defer { temporary.remove() }
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let pruner = AutoPruner(defaults: temporary.defaults, now: { clock })
        var ran: [String] = []

        let first = await pruner.run(candidates()) { candidate in
            ReliefStep(id: candidate.id, title: candidate.name) {
                ran.append(candidate.id)
                return candidate.id == "uv" ? .skipped("uv is running") : .freed(700_000_000)
            }
        }
        #expect(ran == ["uv", "npm"])
        #expect(first.freedBytes == 700_000_000)
        #expect(first.pruned == ["npm cache"])
        #expect(first.skipped == ["uv cache": "uv is running"])

        // Half an hour later the attempt gap has passed. npm ran, so it waits six hours; uv was skipped, so it tries again.
        clock.addTimeInterval(AutoPruner.attemptGap + 1)
        ran = []
        _ = await pruner.run(candidates()) { candidate in
            ReliefStep(id: candidate.id, title: candidate.name) { ran.append(candidate.id); return .freed(1_000_000_000) }
        }
        #expect(ran == ["uv"])

        clock.addTimeInterval(AutoPruner.targetGap + 1)
        ran = []
        _ = await pruner.run(candidates()) { candidate in
            ReliefStep(id: candidate.id, title: candidate.name) { ran.append(candidate.id); return .freed(1) }
        }
        #expect(ran == ["uv", "npm"])
    }

    @Test("a whole attempt isn't repeated within half an hour, whatever happened")
    func attemptGap() async {
        let temporary = TemporaryDefaults()
        defer { temporary.remove() }
        let clock = Date(timeIntervalSince1970: 1_800_000_000)
        let pruner = AutoPruner(defaults: temporary.defaults, now: { clock })
        #expect(pruner.mayAttempt)
        _ = await pruner.run(candidates()) { candidate in
            ReliefStep(id: candidate.id, title: candidate.name) { .failed("tool missing") }
        }
        #expect(!pruner.mayAttempt)
        var ran = 0
        let again = await pruner.run(candidates()) { candidate in
            ReliefStep(id: candidate.id, title: candidate.name) { ran += 1; return .freed(1) }
        }
        #expect(ran == 0 && !again.didAnything)
    }

    @Test("a failure is reported and doesn't stop the next target")
    func failuresContinue() async {
        let temporary = TemporaryDefaults()
        defer { temporary.remove() }
        let pruner = AutoPruner(defaults: temporary.defaults)
        let outcome = await pruner.run(candidates()) { candidate in
            ReliefStep(id: candidate.id, title: candidate.name) { candidate.id == "uv" ? .failed("exit 1") : .freed(300_000_000) }
        }
        #expect(outcome.failed == ["uv cache": "exit 1"])
        #expect(outcome.pruned == ["npm cache"])
    }
}

// MARK: - Watcher

@MainActor
@Suite("Disk watcher")
struct DiskWatcherTests {
    private func storage(_ freeGB: Double, totalGB: Double = 460) -> VolumeStorage {
        VolumeStorage(totalBytes: UInt64(totalGB * Double(gigabyte)), availableBytes: UInt64(freeGB * Double(gigabyte)))
    }

    @Test("each reading reports its level and the one before")
    func levels() {
        var free = 50.0
        let watcher = DiskWatcher(read: { storage(free) }, now: { Date() })
        var readings: [DiskWatcher.Reading] = []
        watcher.onReading = { readings.append($0) }

        watcher.sample()
        free = 15
        watcher.sample()
        free = 6
        watcher.sample()
        free = 2
        watcher.sample()

        #expect(readings.map(\.level) == [.ok, .low, .critical, .emergency])
        #expect(readings.map(\.previousLevel) == [.ok, .ok, .low, .critical])
        #expect(watcher.level == .emergency)
    }

    @Test("a level clears with a margin, so it doesn't flap")
    func hysteresis() {
        var free = 15.0
        let watcher = DiskWatcher(read: { storage(free) }, now: { Date() })
        watcher.sample()
        #expect(watcher.level == .low)
        free = 21
        watcher.sample()
        #expect(watcher.level == .low, "above 20 GB but under 25")
        free = 26
        watcher.sample()
        #expect(watcher.level == .ok)
    }

    @Test("changing a threshold re-evaluates at once")
    func thresholds() {
        let watcher = DiskWatcher(read: { storage(30) }, now: { Date() })
        watcher.sample()
        #expect(watcher.level == .ok)
        watcher.lowGB = 40
        #expect(watcher.level == .low)
    }

    @Test("the burn rate appears once there's a trend, and is quiet when the disk isn't filling")
    func burnRate() {
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        var free = 12.0
        let watcher = DiskWatcher(read: { storage(free) }, now: { clock })
        for _ in 0..<7 {
            watcher.sample()
            clock.addTimeInterval(300)
            free -= 1
        }
        #expect(watcher.burnRate?.timeUntilFull != nil)
        #expect((watcher.burnRate?.bytesPerHour ?? 0) > 10 * Double(gigabyte))
    }

    @Test("it polls faster the emptier the disk gets")
    func intervals() {
        #expect(DiskWatcher.interval(for: .ok) == .seconds(300))
        #expect(DiskWatcher.interval(for: .low) == .seconds(60))
        #expect(DiskWatcher.interval(for: .critical) == .seconds(20))
        #expect(DiskWatcher.interval(for: .emergency) == .seconds(20))
    }

    @Test("an unreadable volume is ignored")
    func unreadable() {
        let watcher = DiskWatcher(read: { nil }, now: { Date() })
        var count = 0
        watcher.onReading = { _ in count += 1 }
        watcher.sample()
        #expect(count == 0 && watcher.storage == nil)
    }
}

// MARK: - Alerts

@MainActor
private final class RecordingNotifier: DiskNotifying {
    var status: UNAuthorizationStatus
    var posted: [DiskAlert] = []
    var requests = 0
    let grants: Bool

    init(status: UNAuthorizationStatus, grants: Bool = true) {
        self.status = status
        self.grants = grants
    }

    func authorization() async -> UNAuthorizationStatus { status }
    func requestAuthorization() async -> Bool {
        requests += 1
        status = grants ? .authorized : .denied
        return grants
    }
    func post(_ alert: DiskAlert) async { posted.append(alert) }
}

@MainActor
@Suite("Disk alerts")
struct DiskAlertsTests {
    private func reading(_ level: DiskLevel, freeGB: Double, burn: BurnRate? = nil) -> DiskWatcher.Reading {
        DiskWatcher.Reading(
            storage: VolumeStorage(totalBytes: 460 * gigabyte, availableBytes: UInt64(freeGB * Double(gigabyte))),
            level: level, previousLevel: .ok, burnRate: burn
        )
    }

    @Test("the permission is asked for the first time a warning is due, not before")
    func asksWhenDue() async {
        let notifier = RecordingNotifier(status: .notDetermined)
        let alerts = DiskAlerts(notifier: notifier)
        await alerts.handle(reading(.ok, freeGB: 100))
        #expect(notifier.requests == 0)
        await alerts.handle(reading(.low, freeGB: 15))
        #expect(notifier.requests == 1)
        #expect(notifier.posted.count == 1)
    }

    @Test("nothing is posted when notifications are denied")
    func denied() async {
        let notifier = RecordingNotifier(status: .denied)
        let alerts = DiskAlerts(notifier: notifier)
        await alerts.handle(reading(.critical, freeGB: 5))
        #expect(notifier.posted.isEmpty && notifier.requests == 0)
    }

    @Test("a warning repeats only on a step up or after two hours")
    func throttles() async {
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let notifier = RecordingNotifier(status: .authorized)
        let alerts = DiskAlerts(notifier: notifier, now: { clock })
        await alerts.handle(reading(.low, freeGB: 15))
        await alerts.handle(reading(.low, freeGB: 14))
        #expect(notifier.posted.count == 1)
        await alerts.handle(reading(.critical, freeGB: 6))
        #expect(notifier.posted.count == 2)
        clock.addTimeInterval(2 * 3600 + 1)
        await alerts.handle(reading(.critical, freeGB: 5))
        #expect(notifier.posted.count == 3)
    }

    @Test("snoozing silences warnings")
    func snooze() async {
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let notifier = RecordingNotifier(status: .authorized)
        let alerts = DiskAlerts(notifier: notifier, now: { clock })
        alerts.snooze()
        await alerts.handle(reading(.emergency, freeGB: 1))
        #expect(notifier.posted.isEmpty)
        clock.addTimeInterval(2 * 3600 + 1)
        await alerts.handle(reading(.emergency, freeGB: 1))
        #expect(notifier.posted.count == 1)
    }

    @Test("the words say how much is left, how long it will last, and what BranchSpace offers")
    func words() throws {
        let now = Date()
        let samples = (0...6).map { DiskSample(date: now.addingTimeInterval(Double($0 - 6) * 300), availableBytes: UInt64(12 * Double(gigabyte)) - UInt64($0) * gigabyte) }
        let burn = try #require(BurnRate(samples: samples, now: now))
        let alert = DiskAlerts.alert(for: reading(.critical, freeGB: 6, burn: burn), growth: "meetily grew 4 GB today.")
        #expect(alert.title.contains("almost full"))
        #expect(alert.title.contains("6"))
        #expect(alert.body.contains("full in ~30 min"))
        #expect(alert.body.contains("meetily grew 4 GB today."))
        #expect(alert.offersActions)
        #expect(DiskAlerts.alert(for: reading(.emergency, freeGB: 2), growth: nil).title.contains("nearly out of space"))
    }

    @Test("an automatic prune says what ran and only offers more when the disk is still low")
    func autoPruneReport() {
        let fine = DiskAlerts.autoPruneAlert(freedBytes: 3 * gigabyte, names: ["uv cache", "npm cache"], remainingLevel: .ok, availableBytes: 30 * gigabyte)
        #expect(fine.title.contains("freed"))
        #expect(fine.body.contains("uv cache, npm cache"))
        #expect(!fine.offersActions)
        let still = DiskAlerts.autoPruneAlert(freedBytes: 1 * gigabyte, names: ["uv cache"], remainingLevel: .critical, availableBytes: 5 * gigabyte)
        #expect(still.offersActions)
        #expect(still.body.contains("open BranchSpace"))
    }

    @Test("durations read naturally")
    func durations() {
        #expect(DiskAlerts.duration(120) == "~2 min")
        #expect(DiskAlerts.duration(40 * 60) == "~40 min")
        #expect(DiskAlerts.duration(3 * 3600) == "~3 hours")
    }
}

// MARK: - Sheet state and settings

@MainActor
@Suite("Free space now: running")
struct ReliefControllerTests {
    @Test("steps run one after another and each result is recorded")
    func sequencing() async {
        let controller = ReliefController()
        var order: [String] = []
        let steps = [
            ReliefStep(id: "a", title: "A") { order.append("a"); return .freed(2 * gigabyte) },
            ReliefStep(id: "b", title: "B") { order.append("b"); return .skipped("uv is running") },
            ReliefStep(id: "c", title: "C") { order.append("c"); return .failed("exit 1") },
            ReliefStep(id: "d", title: "D") { order.append("d"); return .freed(gigabyte) }
        ]
        controller.present()
        await controller.run(steps, availableBefore: 5 * gigabyte)
        #expect(order == ["a", "b", "c", "d"])
        #expect(controller.phase == .finished)
        #expect(controller.freedBytes == 3 * gigabyte)
        #expect(controller.rows.map(\.status) == [.done(2 * gigabyte), .skipped("uv is running"), .failed("exit 1"), .done(gigabyte)])
        #expect(controller.availableBefore == 5 * gigabyte)
    }

    @Test("it can't be dismissed while it runs")
    func dismissal() async {
        let controller = ReliefController()
        controller.present()
        var during: Bool?
        await controller.run([ReliefStep(id: "a", title: "A") {
            controller.dismiss()
            during = controller.isPresented
            return .freed(1)
        }], availableBefore: nil)
        #expect(during == true)
        controller.dismiss()
        #expect(!controller.isPresented)
    }

    @Test("the suggested selection follows what's found until the user changes it")
    func selection() {
        let controller = ReliefController()
        controller.present()
        #expect(controller.selection(suggested: ["a", "b"], available: ["a", "b", "c"]) == ["a", "b"])
        #expect(controller.selection(suggested: ["a", "b", "c"], available: ["a", "b", "c"]) == ["a", "b", "c"], "more arrived")
        controller.toggle("b", currentSelection: ["a", "b"])
        #expect(controller.selection(suggested: ["a", "b", "c"], available: ["a", "b", "c"]) == ["a"])
        #expect(controller.selection(suggested: [], available: ["b"]) == [], "gone rows can't stay selected")
    }

    @Test("presenting again starts fresh")
    func fresh() async {
        let controller = ReliefController()
        controller.present()
        await controller.run([ReliefStep(id: "a", title: "A") { .freed(9) }], availableBefore: nil)
        controller.dismiss()
        controller.present()
        #expect(controller.phase == .choosing && controller.rows.isEmpty && controller.freedBytes == 0)
    }
}

@MainActor
private struct FakeLoginItem: LoginItemControlling {
    final class State { var enabled = false; var fails = false }
    let state = State()
    var isEnabled: Bool { state.enabled }
    func setEnabled(_ enabled: Bool) throws {
        if state.fails { throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not allowed here."]) }
        state.enabled = enabled
    }
}

@MainActor
@Suite("Disk settings")
struct DiskSettingsTests {
    @Test("watching is on by default, and thresholds default to 20 and 8 GB")
    func defaults() {
        let temporary = TemporaryDefaults()
        defer { temporary.remove() }
        let settings = AppSettings(defaults: temporary.defaults, loginItem: FakeLoginItem())
        #expect(settings.watchesDisk && settings.autoPrunes)
        #expect(settings.lowThresholdGB == 20 && settings.criticalThresholdGB == 8)
        #expect(!settings.pinsFreeSpaceInMenuBar && !settings.opensAtLogin)
    }

    @Test("settings persist and notify the watcher")
    func persistsAndNotifies() {
        let temporary = TemporaryDefaults()
        defer { temporary.remove() }
        let settings = AppSettings(defaults: temporary.defaults, loginItem: FakeLoginItem())
        var changes = 0
        settings.onProactiveChange = { changes += 1 }
        settings.watchesDisk = false
        settings.autoPrunes = false
        settings.lowThresholdGB = 30
        #expect(changes == 3)
        let reloaded = AppSettings(defaults: temporary.defaults, loginItem: FakeLoginItem())
        #expect(!reloaded.watchesDisk && !reloaded.autoPrunes && reloaded.lowThresholdGB == 30)
    }

    @Test("critical can never be above low")
    func ordering() {
        let temporary = TemporaryDefaults()
        defer { temporary.remove() }
        let settings = AppSettings(defaults: temporary.defaults, loginItem: FakeLoginItem())
        settings.criticalThresholdGB = 25
        #expect(settings.lowThresholdGB >= settings.criticalThresholdGB)
        settings.lowThresholdGB = 10
        #expect(settings.criticalThresholdGB <= settings.lowThresholdGB)
    }

    @Test("opening at login follows the system's answer and reports a refusal")
    func loginItem() {
        let temporary = TemporaryDefaults()
        defer { temporary.remove() }
        let login = FakeLoginItem()
        let settings = AppSettings(defaults: temporary.defaults, loginItem: login)
        settings.setOpensAtLogin(true)
        #expect(settings.opensAtLogin && login.isEnabled && settings.loginItemProblem == nil)

        login.state.fails = true
        settings.setOpensAtLogin(false)
        #expect(settings.opensAtLogin, "the system refused, so it stays on")
        #expect(settings.loginItemProblem == "Not allowed here.")
    }
}

// MARK: - Trash cleaning, runtimes and what grew

@MainActor
@Suite("Free space now: Trash targets and simulator runtimes")
struct ReliefTrashTests {
    @Test("old items of a Trash target are a choice of their own, counted only when the Trash is emptied too")
    func trashRows() throws {
        let plan = ReliefPlanner.plan(ReliefInputs(measurements: [
            try measurement("antigravity-recordings", freeable: 14 * gigabyte, keepInUse: 12 * gigabyte),
            try measurement("uv", freeable: 1 * gigabyte)
        ]))
        let row = try #require(plan.first { $0.id == "trash-antigravity-recordings" })
        #expect(row.bytes == 12 * gigabyte, "what keeping what's in use moves, not the whole folder")
        #expect(!row.isPermanent && row.runsInBatch)
        #expect(plan.contains { $0.kind == .emptyTrash }, "offered whenever something goes to the Trash, even if the Trash is empty now")
        #expect(!plan.contains { $0.id == "look-antigravity-recordings" })

        let selection = ReliefPlanner.defaultSelection(plan)
        #expect(selection == ["prune-uv"], "moving files and emptying the Trash are the user's call")
        #expect(ReliefPlanner.selectedBytes(plan, selection: ["trash-antigravity-recordings"]) == 0, "moved isn't freed")
        #expect(ReliefPlanner.selectedBytes(plan, selection: ["trash-antigravity-recordings", "empty-trash"]) == 12 * gigabyte)
    }

    @Test("unused simulator runtimes are one permanent row, never chosen by default")
    func runtimeRow() throws {
        let unused = DevDataItem(id: "B", name: "iOS 26.4.1", url: nil, freeableBytes: 8 * gigabyte, lastModified: nil)
        let newest = DevDataItem(id: "A", name: "iOS 26.5", url: nil, freeableBytes: 8 * gigabyte, lastModified: nil, keepReason: "The newest one is kept")
        let plan = ReliefPlanner.plan(ReliefInputs(measurements: [
            try measurement("simulator-runtimes", freeable: 16 * gigabyte, keepInUse: 8 * gigabyte, items: [unused, newest])
        ]))
        let row = try #require(plan.first { $0.kind == .simulatorRuntimes })
        #expect(row.bytes == 8 * gigabyte && row.isPermanent && row.caution != nil)
        #expect(row.title.contains("iOS 26.4.1") && !row.title.contains("26.5"))
        #expect(ReliefPlanner.defaultSelection(plan).isEmpty)
    }

    @Test("an automatic Docker prune counts only what it can remove, not every unused image")
    func dockerEligibility() throws {
        let docker = try measurement("orbstack", freeable: 10 * gigabyte, keepInUse: 100_000_000)
        let candidate = ReliefCandidate(docker)
        #expect(candidate.freeableBytes == 100_000_000)
        let pruner = makeAutoPruner()
        #expect(pruner.eligible([candidate]).isEmpty)
    }

    @Test("what a run moves to the Trash is kept apart from what it freed")
    func movedIsNotFreed() async {
        let controller = ReliefController()
        controller.present()
        await controller.run([
            ReliefStep(id: "a", title: "A") { .moved(3 * gigabyte) },
            ReliefStep(id: "b", title: "B") { .freed(gigabyte) }
        ], availableBefore: nil)
        #expect(controller.freedBytes == gigabyte)
        #expect(controller.movedBytes == 3 * gigabyte)
        controller.trashEmptied(freedBytes: 3 * gigabyte)
        #expect(controller.freedBytes == 4 * gigabyte && controller.movedBytes == 0)
    }
}

/// An auto-pruner on throwaway defaults.
@MainActor
private func makeAutoPruner() -> AutoPruner {
    AutoPruner(defaults: UserDefaults(suiteName: "autoprune-\(UUID().uuidString)")!)
}

@MainActor
private final class RecordingReceipts: ReceiptWriting {
    var planned: [CleanupReceipt] = []
    var results: [CandidateResult] = []
    var finalized: (status: CleanupStatus, paths: [String], bytes: UInt64)?
    func insertPlannedReceipt(_ receipt: CleanupReceipt) async throws { planned.append(receipt) }
    func appendResult(receiptID: String, ordinal: Int, result: CandidateResult) async throws { results.append(result) }
    func finalizeReceipt(id: String, status: CleanupStatus, paths: [String], estimatedBytes: UInt64) async throws {
        finalized = (status, paths, estimatedBytes)
    }
}

private struct NoProcesses: RunningProcessSource {
    func processes() -> [RunningProcess]? { [] }
}

@MainActor
@Suite("Developer Data to the Trash")
struct DevDataTrashSessionTests {
    @Test("a Trash cleanup writes a Trash receipt first, one result per item, and Put Back works on it")
    func receipt() async throws {
        let folder = try TemporaryFolder("devdata-trash")
        defer { folder.remove() }
        let location = try folder.child("browser_recordings")
        let old = try folder.child("browser_recordings/old")
        let target = try #require(DevDataCatalog.target(id: "antigravity-recordings"))
        let item = DevDataItem(id: old.path, name: "old", url: old, freeableBytes: 5_000, lastModified: .distantPast)
        let measurement = DevDataMeasurement(target: target, locations: [location], onDiskBytes: 5_000, freeableBytes: 5_000,
                                             isPartial: false, measuredAt: Date(), items: [item])
        let plan = try #require(DevDataCleaningPlan.target(measurement, level: .keepInUse))
        #expect(plan.isTrash && plan.commands.isEmpty)

        let receipts = RecordingReceipts()
        let cleaner = DevDataCleaner(guardian: InUseGuard(source: NoProcesses()), moveToTrash: { url in
            TrashedItem(url: URL(fileURLWithPath: "/tmp/.Trash").appendingPathComponent(url.lastPathComponent), device: 1, inode: 2)
        })
        var finished = false
        let session = DevDataCleaningSession(plan: plan, cleaner: cleaner, history: receipts) { _ in finished = true }
        await session.runAndWait()

        #expect(finished)
        #expect(session.state == .finished(freedBytes: 5_000, problem: nil))
        #expect(receipts.planned.first?.mode == .trash)
        #expect(receipts.planned.first?.projectID == "devdata:antigravity-recordings")
        #expect(receipts.finalized?.status == .completed)
        let written = CleanupReceipt(id: "r", projectID: "devdata:antigravity-recordings", mode: .trash, createdAt: Date(),
                                     paths: receipts.finalized?.paths ?? [], estimatedBytes: 5_000, status: .completed,
                                     wakeCommand: nil, results: receipts.results)
        #expect(written.canPutBack)
    }

    @Test("a simulator runtime plan deletes exactly the unused runtimes and counts each one's size")
    func runtimePlan() throws {
        let target = try #require(DevDataCatalog.target(id: "simulator-runtimes"))
        let unused = DevDataItem(id: "B", name: "iOS 26.4.1", url: nil, freeableBytes: 8, lastModified: nil)
        let newest = DevDataItem(id: "A", name: "iOS 26.5", url: nil, freeableBytes: 9, lastModified: nil, keepReason: "The newest one is kept")
        let measurement = DevDataMeasurement(target: target, locations: [], onDiskBytes: 17, freeableBytes: 17, isPartial: false,
                                             measuredAt: Date(), items: [unused, newest], keepInUseBytes: 8)
        let keep = try #require(DevDataCleaningPlan.target(measurement, level: .keepInUse))
        #expect(keep.commands.map(\.display) == ["xcrun simctl runtime delete B"])
        #expect(keep.estimatedBytes == 8 && !keep.isTrash)
        let all = try #require(DevDataCleaningPlan.target(measurement, level: .everything))
        #expect(all.commands.count == 2)
    }
}

@Suite("What grew")
struct DevDataGrowthTests {
    private let day: TimeInterval = 86_400

    @Test("growth is measured against the oldest scan between one and eight days ago")
    func deltas() {
        let now = Date()
        let samples = [
            DevDataSizeRecord(targetID: "recordings", measuredAt: now.addingTimeInterval(-10 * day), bytes: 1),
            DevDataSizeRecord(targetID: "recordings", measuredAt: now.addingTimeInterval(-6 * day), bytes: 10 * gigabyte),
            DevDataSizeRecord(targetID: "recordings", measuredAt: now.addingTimeInterval(-2 * day), bytes: 12 * gigabyte),
            DevDataSizeRecord(targetID: "npm", measuredAt: now.addingTimeInterval(-3600), bytes: 1),
        ]
        let deltas = DevDataGrowth.deltas(samples: samples, current: ["recordings": 14 * gigabyte, "npm": 5 * gigabyte, "new": 1], now: now)
        #expect(deltas == ["recordings": Int64(4 * gigabyte)], "npm's only sample is too recent; new has none")
    }

    @Test("a warning names the biggest growth of at least a gigabyte")
    func summary() {
        let names = ["recordings": "Antigravity browser recordings", "npm": "npm cache"]
        #expect(DevDataGrowth.summary(["recordings": Int64(3 * gigabyte), "npm": 600_000_000], names: names)?
            .hasPrefix("Antigravity browser recordings grew") == true)
        #expect(DevDataGrowth.summary(["npm": 600_000_000], names: names) == nil)
    }
}
