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
                    if model.isScanning {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .tint(BranchSpacePalette.purple)
                .disabled(model.isScanning)
                .help("Scan selected project folders")
            }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 10) {
                if let toast = model.toast {
                    CleanupToastView(toast: toast)
                        .id(toast.id)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 16)))
                }
                if model.isScanning {
                    ScanStatusPill(rootName: model.root?.lastPathComponent ?? "selected folder")
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
            .animation(reduceMotion ? .easeOut(duration: 0.25) : .spring(duration: 0.25), value: model.toast?.id)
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
    }

    @ViewBuilder
    private var detailContent: some View {
        switch model.selection {
        case .overview: OverviewView()
        case .worktrees: WorktreesView()
        case .restore: RestoreCenterView()
        case .history: HistoryView()
        }
    }

    private var detailView: some View {
        detailContent
    }
}

private struct ScanStatusPill: View {
    @Environment(AppModel.self) private var model
    let rootName: String

    var body: some View {
        HStack(spacing: 11) {
            ProgressView()
                .controlSize(.small)
                .tint(BranchSpacePalette.purple)
            VStack(alignment: .leading, spacing: 1) {
                Text("Scanning locally…")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BranchSpacePalette.ink)
                Text(model.statusMessage.isEmpty ? rootName : model.statusMessage)
                    .font(.caption)
                    .foregroundStyle(BranchSpacePalette.muted)
                    .lineLimit(1)
            }
            Button("Cancel") { model.cancelScan() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Stop scanning and show the previous results")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(.regularMaterial, in: Capsule())
        .overlay { Capsule().stroke(BranchSpacePalette.purple.opacity(0.16), lineWidth: 1) }
        .shadow(color: .black.opacity(0.20), radius: 20, y: 10)
    }
}
