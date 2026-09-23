import AppKit
import SwiftUI

/// The system sidebar: the three sections, the folder being scanned, and the disk it lives on.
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
            Section {
                ForEach(NavigationItem.allCases, id: \.self) { item in
                    Label(item.title, systemImage: item.systemImage)
                        .badge(badge(for: item))
                        .accessibilityIdentifier("sidebar-\(item.rawValue)")
                        .tag(Optional(item))
                }
            }

            if let root = model.root {
                Section("Location") {
                    Label {
                        Text(root.lastPathComponent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } icon: {
                        Image(systemName: "folder")
                    }
                    .help(branchSpaceCompactPath(root))
                    .contextMenu {
                        Button("Change Folder…") { model.chooseRoot() }
                        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([root]) }
                        Button("Copy Path") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(root.path, forType: .string)
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VolumeFooter()
        }
    }

    private func badge(for item: NavigationItem) -> Int {
        switch item {
        case .overview: return 0
        case .worktrees: return model.presenter.sidebarBadge
        case .activity: return ReceiptPresentation.attentionCount(model.receipts)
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
    }
}
