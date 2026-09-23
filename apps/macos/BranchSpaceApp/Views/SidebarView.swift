import AppKit
import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        return List(selection: $model.sidebarSelection) {
            ForEach(NavigationItem.allCases) { item in
                Label(item.title, systemImage: item.systemImage)
                    .tag(Optional(item))
                    .badge(item == .worktrees ? model.presenter.sidebarBadge : 0)
                    .accessibilityIdentifier("sidebar-\(item.rawValue)")
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 11) {
                BranchSpaceMark()
                Text("BranchSpace")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                if let storage = model.volumeStorage {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Storage")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: Int64(storage.usedBytes), countStyle: .file))
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(ByteCountFormatter.string(fromByteCount: Int64(storage.availableBytes), countStyle: .file))
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.70)
                            Text("available")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        GeometryReader { proxy in
                            Capsule()
                                .fill(.quaternary)
                                .overlay(alignment: .leading) {
                                    Capsule()
                                        .fill(BranchSpacePalette.purpleGradient)
                                        .frame(width: proxy.size.width * storage.usedFraction)
                                }
                        }
                        .frame(height: 6)
                    }
                    .padding(15)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(BranchSpacePalette.specular, lineWidth: 1)
                    }
                }

                HStack(spacing: 8) {
                    Circle()
                        .fill(BranchSpacePalette.teal)
                        .frame(width: 8, height: 8)
                    Text("Local only")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 14)
        }
    }
}
