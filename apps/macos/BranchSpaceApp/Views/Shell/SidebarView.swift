import AppKit
import SwiftUI

/// The system sidebar: the sections and the disk the scanned folder lives on. Scanned folders are listed on Projects.
///
/// It binds straight to `AppModel.sidebarSelection` and reads only boundary values (the presenter's badge, receipts,
/// the cached volume capacity), so a streaming scan never reloads it mid-click.
struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        #if DEBUG
        let _ = RenderProbe.tick("Sidebar")
        #endif
        @Bindable var model = model
        List(selection: $model.sidebarSelection) {
            ForEach(NavigationItem.groups, id: \.title) { group in
                Section {
                    ForEach(group.items, id: \.self) { item in
                        Label(item.title, systemImage: item.systemImage)
                            .badge(badge(for: item))
                            .accessibilityIdentifier("sidebar-\(item.rawValue)")
                            .tag(Optional(item))
                    }
                } header: {
                    if !group.title.isEmpty { Text(group.title) }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VolumeFooter()
        }
    }

    /// A sidebar badge: what My Mac can clean, idle projects, apps to look at, receipts that need attention.
    private func badge(for item: NavigationItem) -> Text? {
        func count(_ value: Int) -> Text? { value > 0 ? Text("\(value)") : nil }
        switch item {
        case .myMac:
            let bytes = model.readyToCleanBytes
            return bytes > 0 ? Text(branchSpaceFormatBytes(bytes)).monospacedDigit() : nil
        case .smartCare: return count(model.careInsights.count)
        case .overview: return count(model.presenter.sidebarBadge)
        case .apps: return count(model.mac.inventory.map { $0.leftovers.count } ?? 0)
        case .worktrees: return nil
        case .activity: return count(ReceiptPresentation.attentionCount(model.receipts))
        case .developerData, .docker: return nil
        }
    }
}

/// The disk the chosen folder lives on: free space, how full it is, and the local-only promise.
private struct VolumeFooter: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.s) {
            UpdateNotice().padding(.bottom, BSSpacing.xs)
            if let storage = model.volumeStorage {
                VStack(alignment: .leading, spacing: BSSpacing.xs + 2) {
                    HStack(alignment: .firstTextBaseline, spacing: BSSpacing.xs) {
                        Text(branchSpaceFormatBytes(storage.availableBytes))
                            .font(BSType.bodyMedium.weight(.semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(storage.availableBytes)))
                        Text("free").font(BSType.body).foregroundStyle(.secondary)
                    }
                    ProgressView(value: storage.usedFraction)
                        .progressViewStyle(.linear)
                        .tint(storage.usedFraction > 0.9 ? BSKindColor.danger : BSColor.accent)
                        .controlSize(.small)
                    Text("\(branchSpaceFormatBytes(storage.usedBytes)) of \(branchSpaceFormatBytes(storage.totalBytes)) used")
                        .font(BSType.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if model.trashedBytes > 0 {
                        // Cleanups go to the Trash; the space only comes back once it's emptied.
                        Button {
                            model.openTrash()
                        } label: {
                            Label("\(branchSpaceFormatBytes(model.trashedBytes)) in the Trash", systemImage: "trash")
                                .font(.caption)
                                .monospacedDigit()
                        }
                        .buttonStyle(.link)
                        .help("Disk space from cleanups returns when you empty the Trash. Click to open it in Finder.")
                    }
                }
                .accessibilityElement(children: .combine)
                .bsAnimation(BSMotion.hero, value: storage.availableBytes)
            }
            Label("Local only — nothing leaves this Mac", systemImage: "lock")
                .font(BSType.caption)
                .foregroundStyle(.secondary)
                .help("BranchSpace works entirely on this Mac. Nothing is uploaded.")
        }
        .padding(.horizontal, BSSpacing.l)
        .padding(.vertical, BSSpacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { await model.refreshDiskState() }
        // The Trash is usually emptied in Finder: re-check when BranchSpace comes back to the front.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refreshDiskState() }
            model.refreshAgentLocations()
            model.addAgentLocationsIfNeeded()
        }
    }
}
