import AppKit
import SwiftUI

/// The system sidebar: the three sections, the folder being scanned, and the disk it lives on.
///
/// It binds straight to `AppModel.sidebarSelection` and reads only boundary values (the presenter's badge, receipts,
/// the cached volume capacity), so a streaming scan never reloads it mid-click.
struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @State private var isDropTargeted = false

    var body: some View {
        #if DEBUG
        let _ = RenderProbe.tick("Sidebar")
        #endif
        @Bindable var model = model
        List(selection: $model.sidebarSelection) {
            ForEach(NavigationItem.sidebarGroups.indices, id: \.self) { index in
                let group = NavigationItem.sidebarGroups[index]
                Section {
                    ForEach(group.items, id: \.self) { item in
                        Label(item.title, systemImage: item.systemImage)
                            .badge(badge(for: item))
                            .accessibilityIdentifier("sidebar-\(item.rawValue)")
                            .tag(Optional(item))
                    }
                } header: {
                    if let title = group.title { Text(title) }
                }
            }

            Section {
                let locked = Set(model.lockedLocations)
                ForEach(model.locations, id: \.self) { location in
                    LocationRow(location: location, canRemove: model.locations.count > 1, isLocked: locked.contains(location))
                }
                // Free: agent worktree folders found on this Mac, which Pro scans automatically.
                ForEach(model.agentLocationSuggestions, id: \.self) { folder in
                    AgentSuggestionRow(folder: folder)
                }
                Button {
                    model.chooseAdditionalLocations()
                } label: {
                    Label {
                        HStack(spacing: BSSpacing.xs) {
                            Text("Add Folder…")
                            if !model.isPro { ProBadge() }
                        }
                    } icon: {
                        Image(systemName: "plus")
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Scan another folder too (⌘O). You can also drop folders here.")
                .accessibilityIdentifier("sidebar-add-folder")
            } header: {
                Text("Locations")
            }
        }
        .listStyle(.sidebar)
        // Drop folders from Finder anywhere on the sidebar to scan them too.
        .dropDestination(for: URL.self) { urls, _ in
            model.addLocations(urls)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: BSRadius.surface, style: .continuous)
                    .strokeBorder(BSColor.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(BSSpacing.s)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .bsAnimation(BSMotion.snappy, value: isDropTargeted)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VolumeFooter()
        }
    }

    private func badge(for item: NavigationItem) -> Text? {
        func count(_ value: Int) -> Text? { value > 0 ? Text("\(value)") : nil }
        switch item {
        case .smartScan:
            // Set when a scan finishes, so a streaming scan never reloads the sidebar.
            let bytes = model.smartScan.foundBytes
            return bytes >= 500_000_000 && model.smartScan.phase != .cleaning ? Text(branchSpaceFormatBytes(bytes)) : nil
        case .worktrees: return count(model.presenter.sidebarBadge)
        case .activity: return count(ReceiptPresentation.attentionCount(model.receipts))
        case .spaceLens, .developerData, .docker: return nil
        }
    }
}

/// One scanned folder, with Reveal, Copy Path and Remove in its context menu.
private struct LocationRow: View {
    @Environment(AppModel.self) private var model
    let location: URL
    let canRemove: Bool
    /// Listed but not scanned: Free scans the first folder only.
    var isLocked = false

    var body: some View {
        let isAgent = AgentWorktrees.agent(for: location) != nil
        Label {
            HStack(spacing: BSSpacing.xs) {
                Text(AgentWorktrees.displayName(for: location))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if isLocked { ProBadge() }
            }
        } icon: {
            Image(systemName: isLocked ? "lock" : isAgent ? "cpu" : "folder")
        }
        .foregroundStyle(isLocked ? .secondary : .primary)
        .help(isLocked ? "Not scanned — Free scans one folder. Pro scans them all." : branchSpaceCompactPath(location))
        .onTapGesture { if isLocked { model.paywall = .locations } }
        .contextMenu {
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([location]) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(location.path, forType: .string)
            }
            Divider()
            Button("Add Folder…") { model.chooseAdditionalLocations() }
            Button("Stop Scanning This Folder") { model.removeLocation(location) }
                .disabled(!canRemove || model.isScanning)
        }
    }
}

/// An agent worktree folder found on this Mac that Free doesn't scan: a click shows what Pro adds.
private struct AgentSuggestionRow: View {
    @Environment(AppModel.self) private var model
    let folder: URL

    var body: some View {
        Label {
            HStack(spacing: BSSpacing.xs) {
                Text(AgentWorktrees.displayName(for: folder))
                    .lineLimit(1)
                ProBadge()
            }
        } icon: {
            Image(systemName: "cpu")
        }
        .foregroundStyle(.secondary)
        .help("\(AgentWorktrees.displayName(for: folder)) keeps worktrees in \(branchSpaceCompactPath(folder)). BranchSpace Pro scans agent folders automatically.")
        .onTapGesture { model.paywall = .locations }
        .contextMenu {
            Button("Don't Suggest This Folder") { model.dismissAgentLocation(folder) }
        }
    }
}

/// The disk the chosen folder lives on: free space, how full it is, and the local-only promise.
private struct VolumeFooter: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.s) {
            if let storage = model.volumeStorage {
                VStack(alignment: .leading, spacing: BSSpacing.xs + 2) {
                    HStack(spacing: BSSpacing.xs) {
                        Text(branchSpaceFormatBytes(storage.availableBytes))
                            .fontWeight(.semibold)
                            .bsRounded()
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(storage.availableBytes)))
                        Text("available").foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    ProgressView(value: storage.usedFraction)
                        .progressViewStyle(.linear)
                        .tint(storage.usedFraction > 0.9 ? BSColor.danger : BSColor.accent)
                        .controlSize(.small)
                    Text("\(branchSpaceFormatBytes(storage.usedBytes)) of \(branchSpaceFormatBytes(storage.totalBytes)) used")
                        .font(.caption)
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
            Label("Local only", systemImage: "lock.shield")
                .font(.caption)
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
