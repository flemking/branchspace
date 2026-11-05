#if DEBUG
import Foundation

/// DEBUG-only launch switches for UI QA, read from the environment once.
///
/// - `BRANCHSPACE_SCAN_DELAY_MS=<n>`: the real scan sleeps `n` ms after each progress report, so the in-progress
///   UI can be inspected on real data. Nothing is faked; the scan just runs slower.
/// - `BRANCHSPACE_ROOT=<path>`: scan this folder instead of the saved root. The root lives in a separate QA
///   defaults domain, so QA against a fixture never changes the user's saved choice.
/// - `BRANCHSPACE_FORCE_ONBOARDING=1`: start with no root so the first-run screen shows, also in the QA domain.
/// - `BRANCHSPACE_EDITION=pro|free`: force an edition (read by `LicenseStore`).
/// - `BRANCHSPACE_PAYWALL=<ProGate raw value>`: open the paywall for that gate on launch, for screenshots.
/// - `BRANCHSPACE_NO_CACHE=1`: skip the saved results on launch, so the first scan starts from empty (for recordings).
/// - `BRANCHSPACE_WINDOW_SIZE=<w>x<h>`: size the main window once on launch, overriding state restoration, for
///   screenshots at a given size (the minimum is 920x600).
/// - `BRANCHSPACE_SECTION=<NavigationItem raw value>`: open that section on launch (`smartScan`, `spaceLens`…).
/// - `BRANCHSPACE_SMART_SCAN=1`: start a Smart Scan on launch, as if Scan was pressed.
/// - `BRANCHSPACE_LENS=<path>`: start Space Lens on that folder on launch.
enum ScanDebugOptions {
    private static let environment = ProcessInfo.processInfo.environment
    private static let qaSuiteName = "com.webxify.branchspace.qa"

    static let scanDelay: TimeInterval? = environment["BRANCHSPACE_SCAN_DELAY_MS"]
        .flatMap(Double.init)
        .flatMap { $0 > 0 ? $0 / 1000 : nil }

    static let rootOverride: URL? = environment["BRANCHSPACE_ROOT"]
        .map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) }

    static let forcesOnboarding = environment["BRANCHSPACE_FORCE_ONBOARDING"] == "1"

    static let skipsCache = environment["BRANCHSPACE_NO_CACHE"] == "1"

    static let section = environment["BRANCHSPACE_SECTION"].flatMap(NavigationItem.init(rawValue:))

    static let startsSmartScan = environment["BRANCHSPACE_SMART_SCAN"] == "1"

    static let lensFolder: URL? = environment["BRANCHSPACE_LENS"]
        .map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) }

    static let paywall = environment["BRANCHSPACE_PAYWALL"].flatMap(ProGate.init(rawValue:))

    static let windowSize: CGSize? = environment["BRANCHSPACE_WINDOW_SIZE"].flatMap { value in
        let parts = value.lowercased().split(separator: "x").compactMap { Double($0) }
        return parts.count == 2 ? CGSize(width: parts[0], height: parts[1]) : nil
    }

    /// A root store backed by the QA defaults domain when a root override or forced onboarding is requested,
    /// otherwise nil (use the real store).
    static func rootStore() -> ProjectRootStore? {
        guard rootOverride != nil || forcesOnboarding, let defaults = UserDefaults(suiteName: qaSuiteName) else { return nil }
        defaults.removePersistentDomain(forName: qaSuiteName)
        let store = ProjectRootStore(defaults: defaults)
        if let rootOverride, !forcesOnboarding { try? store.save(root: rootOverride) }
        return store
    }

    /// The live scan, slowed by `scanDelay` when it is set.
    static func work(wrapping live: @escaping ScanController.ScanWork) -> ScanController.ScanWork {
        guard let scanDelay else { return live }
        return { root, isCancelled, progress in
            try await live(root, isCancelled) { report in
                progress(report)
                Thread.sleep(forTimeInterval: scanDelay)
            }
        }
    }
}
#endif
