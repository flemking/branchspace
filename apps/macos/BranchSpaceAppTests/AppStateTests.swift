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

    @Test("the selected project survives a rescan when it still exists, else falls back to the first")
    func selectionSurvivesRescan() {
        let root = URL(fileURLWithPath: "/tmp/selection-fixture", isDirectory: true)
        let projects = ["a", "b", "c"].map { Fixtures.project($0, under: root) }

        #expect(AppModel.preservedSelection(projects[1].id, in: projects) == projects[1].id)
        #expect(AppModel.preservedSelection("gone", in: projects) == projects[0].id)
        #expect(AppModel.preservedSelection(nil, in: projects) == projects[0].id)
        #expect(AppModel.preservedSelection(projects[1].id, in: []) == nil)
    }
}
