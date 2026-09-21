import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if model.root == nil {
                OnboardingView()
            } else {
                appShell
            }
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

    private var appShell: some View {
        @Bindable var model = model
        return NavigationSplitView {
            SidebarView(selection: $model.selection, projectCount: model.visibleProjectCount)
                .navigationSplitViewColumnWidth(min: 230, ideal: 250, max: 300)
        } detail: {
            detailView
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.82)) {
                        model.scan()
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                        .rotationEffect(.degrees(model.isScanning ? 360 : 0))
                        .animation(
                            reduceMotion
                                ? nil
                                : model.isScanning
                                ? .linear(duration: 1.0).repeatForever(autoreverses: false)
                                : .spring(response: 0.45, dampingFraction: 0.75),
                            value: model.isScanning
                        )
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .tint(BranchSpacePalette.purple)
                .help("Scan selected project folders")
            }
        }
        .overlay(alignment: .bottom) {
            if model.isScanning {
                ScanStatusPill(rootName: model.root?.lastPathComponent ?? "selected folder")
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .padding(.bottom, 18)
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch model.selection {
        case .overview: OverviewView()
        case .worktrees: WorktreesView()
        case .restore: RestoreCenterView()
        case .history: HistoryView()
        case .settings: SettingsView()
        }
    }

    private var detailView: some View {
        ZStack {
            detailContent
                .id(model.selection)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
        }
        .animation(reduceMotion ? nil : .spring(response: 0.52, dampingFraction: 0.88), value: model.selection)
    }
}

private struct ScanStatusPill: View {
    @Environment(AppModel.self) private var model
    let rootName: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(.purple.opacity(0.18))
                    .frame(width: 28, height: 28)
                    .scaleEffect(pulse ? 1.22 : 0.82)
                    .opacity(pulse ? 0.18 : 0.75)
                ProgressView()
                    .controlSize(.small)
                    .tint(BranchSpacePalette.purple)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Scanning locally…")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BranchSpacePalette.ink)
                Text(model.statusMessage.isEmpty ? rootName : model.statusMessage)
                    .font(.caption)
                    .foregroundStyle(BranchSpacePalette.muted)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(.regularMaterial, in: Capsule())
        .overlay { Capsule().stroke(BranchSpacePalette.purple.opacity(0.16), lineWidth: 1) }
        .shadow(color: .black.opacity(0.20), radius: 20, y: 10)
        .onAppear {
            if reduceMotion {
                pulse = true
            } else {
                withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
        }
    }
}
