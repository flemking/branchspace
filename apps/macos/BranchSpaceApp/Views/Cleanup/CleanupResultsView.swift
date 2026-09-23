import SwiftUI

/// The review sheet after a run where something wasn't cleaned: one section per project with its status and every
/// path that wasn't cleaned, with the reason. Review Again re-plans those projects from scratch; Close ends the review.
struct CleanupResultsView: View {
    @Environment(AppModel.self) private var model
    /// The sheet this view is in; Close only ever closes that sheet.
    let sheetID: String
    let results: CleanupResults

    var body: some View {
        Form {
            Section {
                HStack(alignment: .center, spacing: BSSpacing.l) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 26))
                        .foregroundStyle(BSColor.warning)
                        .frame(width: 52, height: 52)
                        .background(BSColor.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: BSRadius.surface, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                        Text("Some cleanups need attention")
                            .font(.bsTitle)
                        Text(results.movedReceipts.isEmpty
                            ? "Nothing was moved to the Trash. Here's why."
                            : "Moved \(branchSpaceFormatBytes(results.movedBytes)) to the Trash. Here's what wasn't cleaned, and why.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, BSSpacing.s)
            }

            ForEach(results.rows) { row in
                Section {
                    ForEach(row.lines) { line in
                        Label {
                            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                                if let name = line.name {
                                    Text(name)
                                        .font(.callout.monospaced())
                                        .lineLimit(1)
                                        .truncationMode(.head)
                                        .help(line.path ?? name)
                                }
                                Text(line.reason)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        } icon: {
                            Image(systemName: line.name == nil ? "info.circle" : "folder")
                                .foregroundStyle(BSColor.warning)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    HStack {
                        Text(row.title)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        badge(for: row.badge)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaBar(edge: .bottom) {
            HStack(spacing: BSSpacing.m) {
                Button("Close") { model.closeCleanupSheet(id: sheetID) }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Review Again") { model.reviewAgain() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(results.retryProjects.isEmpty)
                    .help("Prepare a fresh review for the projects that didn't fully clean")
            }
            .controlSize(.large)
            .padding(.horizontal, BSSpacing.xl)
            .padding(.vertical, BSSpacing.l)
        }
    }

    private func badge(for badge: CleanupResults.Badge) -> some View {
        let tint: Color
        let symbol: String
        switch badge {
        case .completed: tint = BSColor.active; symbol = "checkmark.circle.fill"
        case .partial: tint = BSColor.warning; symbol = "circle.lefthalf.filled"
        case .failed: tint = BSColor.danger; symbol = "xmark.octagon.fill"
        }
        return StatusBadge(safety: SafetyBadge(title: badge.title, tint: tint, systemImage: symbol, detail: badge.title))
    }
}
