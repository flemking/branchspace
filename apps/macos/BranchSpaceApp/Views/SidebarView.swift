import AppKit
import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Binding var selection: NavigationItem
    let projectCount: Int

    var body: some View {
        List {
            ForEach(NavigationItem.allCases) { item in
                SidebarNavigationRow(
                    item: item,
                    isSelected: item == selection,
                    projectCount: item == .worktrees ? projectCount : 0
                ) {
                    selection = item
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(.ultraThinMaterial)
        .tint(BranchSpacePalette.purple)
        .navigationTitle("")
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
                            .stroke(.white.opacity(0.78), lineWidth: 1)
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

private struct SidebarNavigationRow: View {
    let item: NavigationItem
    let isSelected: Bool
    let projectCount: Int
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Label {
                    Text(item.title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                } icon: {
                    Image(systemName: item.systemImage)
                        .font(.system(size: 14, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                }
                Spacer(minLength: 6)
                if projectCount > 0 {
                    Text("\(projectCount)")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(BranchSpacePalette.muted)
                }
                if isHovering && !isSelected {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(BranchSpacePalette.muted.opacity(0.72))
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isSelected
                            ? BranchSpacePalette.purple.opacity(0.13)
                            : isHovering
                            ? Color.primary.opacity(0.055)
                            : .clear
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(
                                isSelected ? BranchSpacePalette.purple.opacity(0.18) : .clear,
                                lineWidth: 1
                            )
                    }
            }
            .scaleEffect(isHovering && !isSelected && !reduceMotion ? 1.012 : 1)
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .accessibilityIdentifier("sidebar-\(item.rawValue)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .listRowInsets(EdgeInsets(top: 2, leading: 10, bottom: 2, trailing: 10))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .animation(reduceMotion ? nil : BranchSpaceMotion.hover, value: isHovering)
        .onHover { hovering in
            isHovering = hovering
        }
    }
}

enum BranchSpacePalette {
    static let purple = Color(red: 0.42, green: 0.33, blue: 0.91)
    static let blue = Color(red: 0.30, green: 0.60, blue: 0.91)
    static let teal = Color(red: 0.32, green: 0.75, blue: 0.73)
    static let ink = Color(red: 0.12, green: 0.13, blue: 0.18)
    static let muted = Color(red: 0.42, green: 0.43, blue: 0.50)
    static let purpleGradient = LinearGradient(
        colors: [Color(red: 0.28, green: 0.10, blue: 0.58), purple, Color(red: 0.64, green: 0.48, blue: 0.98)],
        startPoint: .leading,
        endPoint: .trailing
    )
}

struct BranchSpaceMark: View {
    var size: CGFloat = 30

    var body: some View {
        Group {
            if let iconImage {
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

    private var iconImage: NSImage? {
        guard let url = Bundle.main.url(forResource: "BranchSpaceIcon", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }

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
