import Foundation
import Testing
import BranchSpaceModels
@testable import BranchSpaceApp

@MainActor
@Suite("App settings and selection")
struct AppStateTests {
    @Test("scanOnLaunch defaults to on and persists under BranchSpace.scanOnLaunch")
    func scanOnLaunchSetting() {
        let temporary = TemporaryDefaults()
        defer { temporary.remove() }
        let settings = AppSettings(defaults: temporary.defaults)
        #expect(settings.scanOnLaunch == true)

        settings.scanOnLaunch = false
        #expect(temporary.defaults.object(forKey: "BranchSpace.scanOnLaunch") as? Bool == false)
        #expect(AppSettings(defaults: temporary.defaults).scanOnLaunch == false)
    }

    @Test("appearance defaults to system and persists under BranchSpace.appearance")
    func appearanceSetting() {
        let temporary = TemporaryDefaults()
        defer { temporary.remove() }
        let settings = AppSettings(defaults: temporary.defaults)
        #expect(settings.appearance == .system)

        settings.appearance = .dark
        #expect(temporary.defaults.string(forKey: "BranchSpace.appearance") == "dark")
        #expect(AppSettings(defaults: temporary.defaults).appearance == .dark)

        settings.appearance = .light
        #expect(temporary.defaults.string(forKey: "BranchSpace.appearance") == "light")
        #expect(AppSettings(defaults: temporary.defaults).appearance == .light)
    }

    @Test("an unrecognized stored appearance value falls back to system")
    func appearanceFallsBackOnUnknownStoredValue() {
        let temporary = TemporaryDefaults()
        defer { temporary.remove() }
        temporary.defaults.set("sepia", forKey: "BranchSpace.appearance")
        #expect(AppSettings(defaults: temporary.defaults).appearance == .system)
    }

    @Test("appearance maps to the NSAppearance name it applies, without touching NSApp")
    func appearanceMapsToNSAppearanceName() {
        #expect(AppSettings.nsAppearanceName(for: .system) == nil)
        #expect(AppSettings.nsAppearanceName(for: .light) == .aqua)
        #expect(AppSettings.nsAppearanceName(for: .dark) == .darkAqua)
    }

    @Test("the worktree selection keeps only ids that still exist, and is untouched when none disappeared")
    func selectionSurvivesRescan() {
        let root = URL(fileURLWithPath: "/tmp/selection-fixture", isDirectory: true)
        let projects = ["a", "b", "c"].map { Fixtures.project($0, under: root) }
        let selected: Set = [projects[0].id, projects[2].id]

        #expect(AppModel.prunedSelection(selected, keeping: projects) == selected)
        #expect(AppModel.prunedSelection(selected, keeping: Array(projects.prefix(2))) == [projects[0].id])
        #expect(AppModel.prunedSelection([], keeping: projects).isEmpty)
        #expect(AppModel.prunedSelection(selected, keeping: []).isEmpty)
    }
}
