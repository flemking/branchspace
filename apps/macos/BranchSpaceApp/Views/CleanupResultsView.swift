import SwiftUI

/// The review sheet after a run where something wasn't cleaned: one row per project with its status and every path
/// that wasn't cleaned, with the reason. Review Again re-plans those projects from scratch; Close ends the review.
struct CleanupResultsView: View {
    @Environment(AppModel.self) private var model
    /// The sheet this view is in; Close only ever closes that sheet.
    let sheetID: String
    let results: CleanupResults

    var body: some View {
        ZStack {
            BranchSpaceCanvas()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 13) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(BranchSpacePalette.warning)
                            .frame(width: 44, height: 44)
                            .background(BranchSpacePalette.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Some cleanups need attention")
                                .font(.system(size: 26, weight: .bold, design: .rounded))
                            Text(results.movedReceipts.isEmpty
                                ? "Nothing was moved to the Trash. Here is why."
                                : "Moved \(branchSpaceFormatBytes(results.movedBytes)) to the Trash. Here is what wasn't cleaned, and why.")
                                .font(.subheadline)
                                .foregroundStyle(BranchSpacePalette.muted)
                        }
                        Spacer()
                    }

                    ForEach(results.rows) { row in
                        CleanupResultRow(row: row)
                    }
                }
                .padding(26)
            }
            .scrollIndicators(.hidden)
        }
        .frame(minWidth: 650, minHeight: 500)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                Button("Close") { model.closeCleanupSheet(id: sheetID) }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.bordered)
                Spacer()
                Button {
                    model.reviewAgain()
                } label: {
                    Label("Review Again", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(BranchSpacePalette.purple)
                .disabled(results.retryProjects.isEmpty)
                .help("Build a fresh review for the projects that didn't fully clean")
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 15)
            .background(.regularMaterial)
            .overlay(alignment: .top) { Divider().opacity(0.35) }
        }
    }
}

private struct CleanupResultRow: View {
    let row: CleanupResults.Row

    private var tint: Color {
        row.badge == .completed ? BranchSpacePalette.teal : BranchSpacePalette.warning
    }

    private var systemImage: String {
        switch row.badge {
        case .completed: return "checkmark.circle.fill"
        case .partial: return "circle.lefthalf.filled"
        case .failed: return "xmark.octagon.fill"
        }
    }

    var body: some View {
        BranchSpaceGlassCard(tint: tint) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text(row.title)
                        .font(.headline)
                        .foregroundStyle(BranchSpacePalette.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 10)
                    BranchSpaceStatusPill(row.badge.title, tint: tint, systemImage: systemImage)
                }
                ForEach(row.lines) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: line.name == nil ? "info.circle" : "folder")
                            .font(.caption)
                            .foregroundStyle(BranchSpacePalette.warning)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            if let name = line.name {
                                Text(name)
                                    .font(.caption.monospaced().weight(.semibold))
                                    .foregroundStyle(BranchSpacePalette.ink)
                                    .lineLimit(1)
                                    .truncationMode(.head)
                                    .help(line.path ?? name)
                            }
                            Text(line.reason)
                                .font(.caption)
                                .foregroundStyle(BranchSpacePalette.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(18)
        }
    }
}
