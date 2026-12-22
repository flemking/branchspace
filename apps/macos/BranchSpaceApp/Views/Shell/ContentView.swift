import SwiftUI
import ProServices

/// The main window: first-run onboarding until a folder is chosen, then the split-view shell.
///
/// This view and the shell read only values that change at boundaries — the root, the selection, the cleanup sheet,
/// the alert — never the scan's streaming state, so nothing here re-renders while a scan runs.
struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.root == nil {
                OnboardingView()
            } else {
                AppShell()
            }
        }
        // "Free space now" lives here, above onboarding and the shell, so a low-disk warning can open it whatever is on screen.
        .sheet(isPresented: Binding(
            get: { model.relief.isPresented },
            set: { if !$0 { model.relief.dismiss() } }
        )) {
            ReliefSheet().environment(model)
        }
        .alert("BranchSpace needs attention", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "Unknown error")
        }
    }
}

private struct AppShell: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        #if DEBUG
        let _ = RenderProbe.tick("Shell")
        #endif
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            DetailRouter()
        }
        .toolbar {
            if model.diskWatcher.level != .ok, let storage = model.diskWatcher.storage {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.openRelief()
                    } label: {
                        Label("\(branchSpaceFormatBytes(storage.availableBytes)) left", systemImage: "externaldrive.badge.exclamationmark")
                            .labelStyle(.titleAndIcon)
                            .monospacedDigit()
                            .foregroundStyle(model.diskWatcher.level >= .critical ? BSColor.danger : BSColor.warning)
                    }
                    .help("Your disk is getting full. Free space now (⇧⌘F)")
                    .accessibilityIdentifier("toolbar-free-space")
                }
            }
            // Scan reads the project folders, so it lives on Projects (and shows its progress anywhere while it runs).
            // The other pages have their own refresh; two side by side only raised the question of which to press.
            if model.selection == .overview || model.selection == .worktrees || model.isScanning {
                ToolbarItem(placement: .primaryAction) {
                    ScanToolbarControl()
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        // The review lives here, not in one section, so a prepared review appears whatever section is visible.
        // The setter closes only the sheet this render presented: a late nil written back after a programmatic
        // dismissal (say, Review Again) can never discard a newer review.
        .sheet(item: Binding(
            get: { model.cleanupSheet },
            set: { [presentedID = model.cleanupSheet?.id] newValue in
                if newValue == nil, let presentedID { model.closeCleanupSheet(id: presentedID) }
            }
        )) { sheet in
            ReviewCleanupView(review: sheet.review, results: sheet.results)
                .environment(model)
        }
        .sheet(item: Binding(get: { model.paywall }, set: { model.paywall = $0 })) { gate in
            PaywallView(gate: gate)
                .environment(model)
        }
        .sheet(item: Binding(get: { model.devDataCleaning }, set: { model.devDataCleaning = $0 })) { session in
            DevDataCleanSheet(session: session)
        }
    }
}

/// The detail column: the selected section, titled in the toolbar, with the cleanup toast floating over it.
private struct DetailRouter: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TimelineView(.everyMinute) { _ in
            content
                .navigationTitle(model.selection.title)
                .navigationSubtitle(subtitle)
        }
        .overlay(alignment: .bottom) {
            ToastOverlay()
        }
        .sheet(item: Binding(get: { model.wakeSession }, set: { model.wakeSession = $0 })) { session in
            WakeSheet(session: session)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.selection {
        case .myMac: MyMacView()
        case .smartCare: SmartCareView()
        case .apps: AppsView()
        case .overview, .worktrees: ProjectsView()
        case .activity: ActivityView()
        case .developerData: DeveloperDataView()
        case .docker: DockerView()
        }
    }

    private var subtitle: String {
        if model.selection == .docker {
            guard let inventory = model.docker.inventory else { return model.docker.isAvailable == false ? "Not running" : "Asking Docker…" }
            return (inventory.engine.map { "\($0) · " } ?? "") + "\(inventory.images.count) images · \(inventory.containers.count) containers (\(inventory.containers.filter(\.isRunning).count) running) · \(inventory.volumes.count) volumes"
        }
        if model.selection == .developerData {
            let data = model.developerData
            if data.isScanning && data.measurements.isEmpty { return "Measuring…" }
            let found = "\(branchSpaceFormatBytes(data.totalOnDiskBytes)) outside your projects"
            return data.isScanning ? "\(found) · measuring…" : found
        }
        if model.selection == .myMac {
            let mac = model.mac
            if mac.isScanning {
                return mac.progress.map { "Measuring… \(branchSpaceFormatBytes($0.bytes)) so far" } ?? "Measuring your Mac…"
            }
            guard let storage = model.volumeStorage else { return "" }
            return "\(branchSpaceFormatBytes(storage.availableBytes)) free of \(branchSpaceFormatBytes(storage.totalBytes))"
        }
        if model.selection == .smartCare {
            guard model.settings.smartScan else { return "Off" }
            let count = model.careInsights.count
            return count == 0 ? "Watching · all caught up" : "Watching · \(count) noticed"
        }
        if model.selection == .apps {
            guard let inventory = model.mac.inventory else { return "Reading your apps…" }
            return "\(inventory.apps.count) apps · \(branchSpaceFormatBytes(inventory.appBytes)) with the data they keep in your Library"
        }
        if model.selection == .activity {
            let count = model.receipts.count
            guard count > 0 else { return "No cleanups yet" }
            return "\(count) cleanup\(count == 1 ? "" : "s") · \(branchSpaceFormatBytes(ReceiptPresentation.recoveredBytes(model.receipts))) recovered"
        }
        let locations = model.locations
        let rootName = locations.count > 1 ? "\(locations.count) locations" : (model.root.map { AgentWorktrees.displayName(for: $0) } ?? "")
        if model.isScanning { return "Scanning \(rootName)…" }
        guard let scannedAt = model.lastScannedAt else { return rootName }
        return "\(rootName) · Scanned \(scannedAt.formatted(.relative(presentation: .named)))"
    }
}
