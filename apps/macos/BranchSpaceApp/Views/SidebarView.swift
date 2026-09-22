import AppKit
import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Binding var selection: NavigationItem
    let projectCount: Int

    /// `List(selection:)` needs an optional binding; `selection` itself never goes nil, since deselecting
    /// a sidebar row isn't a state the rest of the app understands.
    private var selectionBinding: Binding<NavigationItem?> {
        Binding(
            get: { selection },
            set: { newValue in
                if let newValue { selection = newValue }
            }
        )
    }

    var body: some View {
        List(selection: selectionBinding) {
            ForEach(NavigationItem.allCases) { item in
                Label(item.title, systemImage: item.systemImage)
                    .tag(item)
                    .badge(item == .worktrees ? projectCount : 0)
                    .accessibilityIdentifier("sidebar-\(item.rawValue)")
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(.ultraThinMaterial)
        .tint(BranchSpacePalette.purple)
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

struct BranchSpaceMark: View {
    var size: CGFloat = 30

    var body: some View {
        Group {
            if let iconImage = Self.iconImage {
                Image(nsImage: iconImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                fallbackMark
            }
        }
        .frame(width: size, height: size)
        .shadow(color: BranchSpacePalette.purple.opacity(0.20), radius: 10, y: 5)
    }

    private static let iconImage: NSImage? = {
        guard let url = Bundle.main.url(forResource: "BranchSpaceIcon", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()

    private var fallbackMark: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.48, green: 0.31, blue: 0.92), BranchSpacePalette.purple, Color(red: 0.23, green: 0.15, blue: 0.47)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
                .stroke(.white.opacity(0.92), lineWidth: max(1.5, size * 0.07))
                .frame(width: size * 0.45, height: size * 0.54)
                .rotationEffect(.degrees(24))
        }
    }
}
