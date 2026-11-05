import AppKit
import SwiftUI

/// Space Lens: what fills a folder, as bubbles you can open and clear. Pick a folder, press Scan, click to dig in,
/// check what can go, Move to Trash.
struct SpaceLensView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let lens = model.spaceLens
        ZStack {
            HeroBackdrop(tint: BSColor.hibernated, secondary: BSColor.accent)
            Group {
                switch lens.phase {
                case .idle: LensStart()
                case .scanning: LensScanning()
                case .ready: LensBrowser()
                case .failed(let message): LensFailed(message: message)
                }
            }
            .transition(.opacity)
        }
        .bsAnimation(BSMotion.smooth, value: lens.phase)
    }
}

// MARK: - Start

private struct LensStart: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: BSSpacing.xl) {
            Spacer(minLength: BSSpacing.xl)
            HeroEmblem(symbol: "circle.hexagongrid.fill", tint: BSColor.hibernated)
            HeroTitle(title: "Space Lens", subtitle: "See what fills your disk at a glance, and clear the big stuff in a few clicks.")
            FolderMenu()
            Spacer(minLength: BSSpacing.xl)
            BigRoundButton(title: "Scan") { model.spaceLens.scan() }
                .accessibilityIdentifier("space-lens-scan")
            Spacer().frame(height: BSSpacing.l)
        }
        .padding(BSSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Which folder to look at: Home, a project folder, or any other.
private struct FolderMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let lens = model.spaceLens
        Menu {
            Button("Home") { lens.target = FileManager.default.homeDirectoryForCurrentUser }
            if !model.locations.isEmpty {
                Section("Project folders") {
                    ForEach(model.locations, id: \.self) { url in
                        Button(url.lastPathComponent) { lens.target = url }
                    }
                }
            }
            Divider()
            Button("Choose Folder…") { lens.chooseFolder() }
        } label: {
            HStack(spacing: BSSpacing.s) {
                Image(systemName: lens.targetName == "Home" ? "house.fill" : "folder.fill")
                    .foregroundStyle(BSColor.hibernated)
                Text(lens.targetName).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .font(.callout.weight(.medium))
            .padding(.horizontal, BSSpacing.l)
            .padding(.vertical, BSSpacing.s + 2)
            .frame(minWidth: 200)
            .glassEffect(.regular, in: .capsule)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

// MARK: - Scanning

private struct LensScanning: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let lens = model.spaceLens
        VStack(spacing: BSSpacing.xl) {
            Spacer(minLength: BSSpacing.xl)
            HeroEmblem(symbol: "circle.hexagongrid.fill", tint: BSColor.hibernated, isBusy: true)
            VStack(spacing: BSSpacing.xs) {
                Text(branchSpaceFormatBytes(lens.scannedBytes))
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(lens.scannedBytes)))
                Text("Looking through \(lens.targetName) · \(lens.scannedItems.formatted()) items")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: BSSpacing.xl)
            BigRoundButton(title: "Stop", isProminent: false) { lens.cancel() }
            Spacer().frame(height: BSSpacing.l)
        }
        .padding(BSSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct LensFailed: View {
    @Environment(AppModel.self) private var model
    let message: String

    var body: some View {
        BSEmptyState(
            title: "Space Lens couldn't look there",
            systemImage: "exclamationmark.triangle",
            detail: message,
            actionTitle: "Try Again",
            action: { model.spaceLens.scan() }
        )
    }
}

// MARK: - Browser

/// The map: the folder's contents as a list on the left and bubbles on the right, with the selection at the bottom.
private struct LensBrowser: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirming = false

    var body: some View {
        let lens = model.spaceLens
        if let node = lens.current {
            HStack(spacing: 0) {
                LensList(node: node)
                    .frame(width: 330)
                    .glassEffect(.regular, in: .rect(cornerRadius: BSRadius.hero))
                    .padding([.leading, .vertical], BSSpacing.l)
                ZStack {
                    BubbleMap(node: node)
                        .id(node.id)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                    if lens.isOpeningFolder {
                        ProgressView().controlSize(.large)
                    }
                }
                .bsAnimation(BSMotion.smooth, value: node.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .bsBottomBar { bottomBar }
            .overlay(alignment: .bottom) { RemovalBanner().padding(.bottom, 76) }
            .toolbar {
                ToolbarItemGroup {
                    Button {
                        lens.reset()
                    } label: {
                        Label("Choose Another Folder", systemImage: "folder")
                    }
                    .help("Back to the Space Lens start")
                    Button {
                        lens.scan()
                    } label: {
                        Label("Scan Again", systemImage: "arrow.clockwise")
                    }
                    .help("Measure \(lens.targetName) again")
                }
            }
            .confirmationDialog(confirmTitle, isPresented: $isConfirming) {
                Button("Move to Trash", role: .destructive) {
                    Task {
                        _ = await lens.removeSelected()
                        await model.refreshDiskState()
                    }
                }
            } message: {
                Text("You can put them back from the Trash, or with Undo right after.")
            }
        }
    }

    private var confirmTitle: String {
        let lens = model.spaceLens
        let count = lens.selectedNodes.count
        return "Move \(count) item\(count == 1 ? "" : "s") (\(branchSpaceFormatBytes(lens.selectedBytes))) to the Trash?"
    }

    private var bottomBar: some View {
        let lens = model.spaceLens
        let count = lens.selectedNodes.count
        return HStack(spacing: BSSpacing.m) {
            if count > 0 {
                Text("\(count) selected · \(branchSpaceFormatBytes(lens.selectedBytes))")
                    .monospacedDigit()
                Button("Clear") { lens.selection = [] }
                    .buttonStyle(.link)
            } else {
                Text("Check items to move them to the Trash. Locked ones hold source code, Git history or app data.")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                isConfirming = true
            } label: {
                Label("Move to Trash", systemImage: "trash")
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(count == 0 || lens.isRemoving)
        }
        .font(.callout)
        .padding(.horizontal, BSSpacing.l)
        .padding(.vertical, BSSpacing.m)
    }
}

/// "Moved 4 GB to the Trash — Undo", for a few seconds after a removal.
private struct RemovalBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let lens = model.spaceLens
        if let removal = lens.lastRemoval {
            HStack(spacing: BSSpacing.m) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(BSColor.active)
                Text("Moved \(branchSpaceFormatBytes(removal.bytes)) to the Trash")
                    .monospacedDigit()
                Button("Undo") {
                    lens.undoRemoval()
                    Task { await model.refreshDiskState() }
                }
                .buttonStyle(.glass)
                Button {
                    lens.dismissRemoval()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss")
            }
            .font(.callout.weight(.medium))
            .padding(.horizontal, BSSpacing.l)
            .padding(.vertical, BSSpacing.s)
            .glassEffect(.regular, in: .capsule)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: removal.bytes) {
                try? await Task.sleep(for: .seconds(12))
                lens.dismissRemoval()
            }
        }
    }
}

// MARK: - List

private struct LensList: View {
    @Environment(AppModel.self) private var model
    let node: LensNode

    var body: some View {
        let lens = model.spaceLens
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: BSSpacing.s) {
                Button {
                    lens.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .disabled(lens.stack.count < 2)
                .keyboardShortcut("[", modifiers: .command)
                .help("Back")
                VStack(alignment: .leading, spacing: 0) {
                    Text(node.name)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(branchSpaceFormatBytes(node.bytes))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .padding(BSSpacing.m)

            Breadcrumbs()
                .padding(.horizontal, BSSpacing.m)
                .padding(.bottom, BSSpacing.s)

            Divider()

            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(node.children.filter { $0.bytes > 0 }) { child in
                        LensRow(node: child)
                    }
                }
                .padding(BSSpacing.s)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
        }
    }
}

private struct Breadcrumbs: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let lens = model.spaceLens
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Array(lens.stack.enumerated()), id: \.offset) { index, item in
                    if index > 0 {
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    }
                    Button(item.name) { lens.goUp(to: index) }
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(index == lens.stack.count - 1 ? .primary : .secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

private struct LensRow: View {
    @Environment(AppModel.self) private var model
    let node: LensNode

    var body: some View {
        let lens = model.spaceLens
        let verdict = lens.verdict(for: node)
        let isSelected = lens.selection.contains(node.id)
        let isHovered = lens.hovered == node.id
        HStack(spacing: BSSpacing.s) {
            if verdict.isAllowed {
                Toggle("", isOn: Binding(get: { isSelected }, set: { _ in lens.toggle(node) }))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .accessibilityLabel("Select \(node.name)")
            } else {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(width: 16)
                    .help(verdict.reason ?? "")
            }
            Image(systemName: LensStyle.symbol(node.kind))
                .foregroundStyle(LensStyle.color(node.kind))
                .frame(width: 18)
            Text(node.name)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: BSSpacing.s)
            Text(branchSpaceFormatBytes(node.bytes))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if LensStyle.opens(node) {
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            } else {
                Color.clear.frame(width: 8)
            }
        }
        .font(.callout)
        .padding(.vertical, 5)
        .padding(.horizontal, BSSpacing.s)
        .background {
            RoundedRectangle(cornerRadius: BSRadius.control, style: .continuous)
                .fill(isSelected ? BSColor.accent.opacity(0.16) : (isHovered ? Color.primary.opacity(0.07) : .clear))
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering { lens.hovered = node.id } else if lens.hovered == node.id { lens.hovered = nil }
        }
        .onTapGesture {
            if LensStyle.opens(node) { lens.open(node) } else { lens.toggle(node) }
        }
        .contextMenu { LensContextMenu(node: node) }
        .help(verdict.reason.map { "\(node.name) — \($0)" } ?? node.name)
    }
}

private struct LensContextMenu: View {
    @Environment(AppModel.self) private var model
    let node: LensNode

    var body: some View {
        let lens = model.spaceLens
        if LensStyle.opens(node) {
            Button("Open") { lens.open(node) }
        }
        if lens.verdict(for: node).isAllowed {
            Button(lens.selection.contains(node.id) ? "Deselect" : "Select") { lens.toggle(node) }
        }
        if node.kind != .grouped {
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(node.url.path, forType: .string)
            }
        }
    }
}

// MARK: - Bubbles

/// Colors, symbols and behavior per kind, shared by the list and the bubbles.
enum LensStyle {
    static func color(_ kind: LensKind) -> Color {
        switch kind {
        case .folder: BSColor.recent
        case .file: Color.gray
        case .rebuildable: BSColor.accent
        case .repository: BSColor.active
        case .app: BSColor.hibernated
        case .grouped: Color.gray.opacity(0.7)
        }
    }

    static func symbol(_ kind: LensKind) -> String {
        switch kind {
        case .folder: "folder.fill"
        case .file: "doc.fill"
        case .rebuildable: "shippingbox.fill"
        case .repository: "arrow.triangle.branch"
        case .app: "app.fill"
        case .grouped: "ellipsis.circle.fill"
        }
    }

    static func opens(_ node: LensNode) -> Bool { node.isDirectory && node.kind != .grouped }
}

/// A bubble per item, sized by what it takes up. The layout is worked out once per folder and size.
private struct BubbleMap: View {
    let node: LensNode
    private static let limit = 36
    private static let inset: CGFloat = 20

    var body: some View {
        GeometryReader { proxy in
            let items = Array(node.children.filter { $0.bytes > 0 }.prefix(Self.limit))
            let area = CGSize(width: max(proxy.size.width - Self.inset * 2, 1), height: max(proxy.size.height - Self.inset * 2, 1))
            let bubbles = BubbleLayout.pack(items.map { Double($0.bytes) }, in: area, spacing: 4)
            ZStack {
                ForEach(Array(zip(items, bubbles)), id: \.0.id) { item, bubble in
                    BubbleView(node: item, radius: bubble.radius)
                        .position(x: bubble.center.x + Self.inset, y: bubble.center.y + Self.inset)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .overlay {
            if node.children.allSatisfy({ $0.bytes == 0 }) {
                Text("This folder is empty").foregroundStyle(.secondary)
            }
        }
    }
}

private struct BubbleView: View {
    @Environment(AppModel.self) private var model
    let node: LensNode
    let radius: CGFloat

    var body: some View {
        let lens = model.spaceLens
        let isHovered = lens.hovered == node.id
        let isSelected = lens.selection.contains(node.id)
        let color = LensStyle.color(node.kind)
        Circle()
            .fill(
                RadialGradient(
                    colors: [color.opacity(isHovered ? 0.85 : 0.62), color.opacity(isHovered ? 0.5 : 0.3)],
                    center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: max(radius * 1.6, 1)
                )
            )
            .overlay {
                Circle().strokeBorder(isSelected ? BSColor.accent : color.opacity(0.8), lineWidth: isSelected ? 3 : 1)
            }
            .overlay { label }
            .overlay(alignment: .topTrailing) {
                if isSelected, radius > 18 {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white, BSColor.accent)
                        .offset(x: -radius * 0.12, y: radius * 0.12)
                }
            }
            .frame(width: max(radius * 2, 1), height: max(radius * 2, 1))
            .contentShape(Circle())
            .onHover { hovering in
                if hovering { lens.hovered = node.id } else if lens.hovered == node.id { lens.hovered = nil }
            }
            .onTapGesture {
                if LensStyle.opens(node) { lens.open(node) } else { lens.toggle(node) }
            }
            .contextMenu { LensContextMenu(node: node) }
            .help("\(node.name) — \(branchSpaceFormatBytes(node.bytes))")
            .bsAnimation(BSMotion.snappy, value: isHovered)
            .accessibilityElement()
            .accessibilityLabel("\(node.name), \(branchSpaceFormatBytes(node.bytes))")
            .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var label: some View {
        if radius > 26 {
            VStack(spacing: 2) {
                if radius > 52 {
                    Image(systemName: LensStyle.symbol(node.kind))
                        .font(.system(size: min(radius * 0.28, 26)))
                }
                Text(node.name)
                    .font(radius > 70 ? .callout.weight(.semibold) : .caption.weight(.semibold))
                    .lineLimit(radius > 60 ? 2 : 1)
                    .truncationMode(.middle)
                Text(branchSpaceFormatBytes(node.bytes))
                    .font(radius > 70 ? .caption : .caption2)
                    .monospacedDigit()
                    .opacity(0.85)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            .multilineTextAlignment(.center)
            .padding(radius * 0.22)
            .frame(width: radius * 2, height: radius * 2)
            .allowsHitTesting(false)
        }
    }
}
