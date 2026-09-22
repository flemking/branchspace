import SwiftUI

/// The toast at the bottom of the main window after a cleanup or a Put Back. It hides itself after
/// `CleanupToast.visibleDuration`; the countdown pauses while the pointer is over it.
struct CleanupToastView: View {
    @Environment(AppModel.self) private var model
    let toast: CleanupToast
    @State private var isHovering = false

    private static let tick: Duration = .milliseconds(100)

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: toast.actions.contains(.putBack) ? "trash.fill" : "arrow.uturn.backward.circle.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(BranchSpacePalette.purple)
                .frame(width: 34, height: 34)
                .background(BranchSpacePalette.purple.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BranchSpacePalette.ink)
                if let subtitle = toast.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(BranchSpacePalette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if toast.actions.contains(.putBack) {
                Button("Put Back") { model.putBack(toast.receipts) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(model.isPuttingBack || model.isExecutingCleanup)
                    .help("Move these folders back where they were")
            }
            if toast.actions.contains(.showInTrash) {
                Button("Show in Trash") { model.showInTrash(toast.receipts) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Select these folders in the Trash")
            }
            Button {
                model.dismissToast(toast.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(BranchSpacePalette.muted)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Dismiss")
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: 580)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(BranchSpacePalette.purple.opacity(0.16), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.20), radius: 20, y: 10)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .contain)
        .task(id: toast.id) {
            // Count down only while the pointer is away, so hovering pauses the timer.
            var remaining = CleanupToast.visibleDuration
            while remaining > .zero {
                do { try await Task.sleep(for: Self.tick) } catch { return }
                if !isHovering { remaining -= Self.tick }
            }
            model.dismissToast(toast.id)
        }
    }
}
