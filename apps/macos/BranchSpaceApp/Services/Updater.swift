import Foundation
import Observation
import Sparkle

/// Automatic updates through Sparkle, from the appcast next to the website (`SUFeedURL` in Info.plist). Updates are
/// verified with the EdDSA key in `SUPublicEDKey` before anything installs. The first check asks the user; after that
/// Sparkle checks every few hours in the background (`SUScheduledCheckInterval` in Info.plist).
///
/// BranchSpace stays open for days, so "installs when you quit" isn't enough: `waiting` says an update is there, and
/// the menu bar and the sidebar show it with a button.
@MainActor
@Observable
final class Updater {
    private let controller: SPUStandardUpdaterController?
    private(set) var canCheckForUpdates = false
    private var observation: NSKeyValueObservation?
    /// Sparkle keeps its delegate weakly.
    @ObservationIgnored private let events = UpdaterEvents()

    /// An update to tell the user about.
    enum Waiting: Equatable {
        /// Downloaded and checked: a restart installs it.
        case ready(version: String)
        /// Found, not downloaded: Sparkle's window has the notes and the Install button.
        case available(version: String)

        var title: String {
            switch self {
            case .ready(let version): "BranchSpace \(version) is ready"
            case .available(let version): "BranchSpace \(version) is out"
            }
        }

        var action: String {
            switch self {
            case .ready: "Restart to Update"
            case .available: "See What's New…"
            }
        }
    }

    var waiting: Waiting?
    @ObservationIgnored var restartAndInstall: (() -> Void)?

    /// The button next to `waiting`.
    func installWaiting() {
        if let restartAndInstall { restartAndInstall() } else { checkForUpdates() }
    }

    init() {
        // Debug builds run from dist/ and would try to "update" themselves to the release; leave updates to real builds,
        // unless BRANCHSPACE_UPDATES=1 asks for them to try the Updates settings (shares the installed app's defaults).
        #if DEBUG
        let enabled = ProcessInfo.processInfo.environment["BRANCHSPACE_UPDATES"] == "1"
        #else
        let enabled = true
        #endif
        let hasFeed = (Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String).map { !$0.isEmpty } ?? false
        let hasKey = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String).map { !$0.isEmpty } ?? false
        controller = enabled && hasFeed && hasKey
            ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: events, userDriverDelegate: events)
            : nil
        events.updater = self
        observation = controller?.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            let canCheck = updater.canCheckForUpdates
            Task { @MainActor in self?.canCheckForUpdates = canCheck }
        }
    }

    var isAvailable: Bool { controller != nil }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
        lastCheck = controller?.updater.lastUpdateCheckDate
    }

    // MARK: Settings (Sparkle keeps them in its own defaults, so the update window's checkbox stays in step)

    /// Checks the appcast about once a day.
    var checksAutomatically: Bool {
        get { access(keyPath: \.checksAutomatically); return controller?.updater.automaticallyChecksForUpdates ?? false }
        set { withMutation(keyPath: \.checksAutomatically) { controller?.updater.automaticallyChecksForUpdates = newValue } }
    }

    /// Downloads a new version in the background and installs it when BranchSpace quits.
    var downloadsAutomatically: Bool {
        get { access(keyPath: \.downloadsAutomatically); return controller?.updater.automaticallyDownloadsUpdates ?? false }
        set { withMutation(keyPath: \.downloadsAutomatically) { controller?.updater.automaticallyDownloadsUpdates = newValue } }
    }

    /// False when an admin or the build turned silent installs off.
    var allowsAutomaticDownloads: Bool { controller?.updater.allowsAutomaticUpdates ?? false }

    private(set) var lastCheck: Date?

    /// Re-reads the last check (Sparkle's background checks don't notify).
    func refreshLastCheck() { lastCheck = controller?.updater.lastUpdateCheckDate }
}

/// What Sparkle reports, turned into `Updater.waiting`.
@MainActor
private final class UpdaterEvents: NSObject, SPUUpdaterDelegate, @MainActor SPUStandardUserDriverDelegate {
    weak var updater: Updater?

    /// Automatic install is on and the update is downloaded. Taking it over keeps Sparkle from asking a week later; it
    /// still installs by itself if the user quits first.
    func updater(_ sparkle: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        updater?.restartAndInstall = immediateInstallHandler
        updater?.waiting = .ready(version: item.displayVersionString)
        return true
    }

    /// Automatic install is off: Sparkle's own window would open behind whatever the user is doing, so say it here instead.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !handleShowingUpdate { updater?.waiting = .available(version: update.displayVersionString) }
    }

    func standardUserDriverWillFinishUpdateSession() {
        if case .available = updater?.waiting { updater?.waiting = nil }
    }
}
