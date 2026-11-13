import Foundation
import Observation
import Sparkle

/// Automatic updates through Sparkle, from the appcast next to the website (`SUFeedURL` in Info.plist). Updates are
/// verified with the EdDSA key in `SUPublicEDKey` before anything installs. The first check asks the user; after that
/// Sparkle checks daily in the background.
@MainActor
@Observable
final class Updater {
    private let controller: SPUStandardUpdaterController?
    private(set) var canCheckForUpdates = false
    private var observation: NSKeyValueObservation?

    init() {
        // Debug builds run from dist/ and would try to "update" themselves to the release; leave updates to real builds.
        #if DEBUG
        controller = nil
        #else
        let hasFeed = (Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String).map { !$0.isEmpty } ?? false
        let hasKey = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String).map { !$0.isEmpty } ?? false
        controller = hasFeed && hasKey
            ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
            : nil
        #endif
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
