import AppKit
import SwiftUI

/// The toast after a cleanup or a Put Back, floating in glass over the bottom of the detail column. A cleanup that
/// moved something lands with a spring, a bounce of the trash symbol and a haptic tick: the reclaim moment.
struct ToastOverlay: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let toast = model.toast {
                ToastCard(toast: toast)
                    .id(toast.id)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.96)))
            }
        }
        .padding(.horizontal, BSSpacing.xl)
        .padding(.bottom, BSSpacing.l + 56) // Clears the bottom bar that My Mac, Projects and others keep there.
        .bsAnimation(BSMotion.celebrate, value: model.toast?.id)
    }
}

/// One toast. It hides itself after `CleanupToast.visibleDuration`; the countdown pauses while the pointer is over it.
private struct ToastCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    let toast: CleanupToast
    @State private var isHovering = false
    @State private var landed = false

    private static let tick: Duration = .milliseconds(100)
    private var isReclaim: Bool { toast.actions.contains(.putBack) }

    var body: some View {
        HStack(alignment: .center, spacing: BSSpacing.m) {
            Image(systemName: isReclaim ? "trash.fill" : "arrow.uturn.backward.circle.fill")
                .font(.title2)
                .foregroundStyle(BSColor.accent)
                .symbolEffect(.bounce, value: landed)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                Text(toast.title)
                    .font(.headline)
                    .bsRounded()
                    .monospacedDigit()
                if let subtitle = toast.subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if toast.actions.contains(.putBack) {
                Button("Put Back") { model.putBack(toast.receipts) }
                    .disabled(model.isPuttingBack || model.isExecutingCleanup)
                    .help("Move these folders back where they were")
            }
            if toast.actions.contains(.showInTrash) {
                Button("Show in Trash") { model.showInTrash(toast.receipts) }
                    .help("Select these folders in the Trash")
            }
            Button {
                model.dismissToast(toast.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            // Neutral glass: dismissing never takes the accent.
            .glassEffect(.regular.interactive(), in: .circle)
            .help("Dismiss")
            .accessibilityLabel("Dismiss")
        }
        .buttonStyle(.bordered)
        .padding(.horizontal, BSSpacing.l)
        .padding(.vertical, BSSpacing.m)
        .frame(maxWidth: 600)
        .glassEffect(.regular, in: .rect(cornerRadius: BSRadius.hero))
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .contain)
        .sensoryFeedback(.levelChange, trigger: landed) { _, landed in landed && isReclaim }
        .onAppear {
            landed = true
            // Edit ▸ Undo (⌘Z) puts a cleanup back, the way it undoes a move to the Trash in Finder.
            if isReclaim, let undoManager {
                let receipts = toast.receipts
                undoManager.registerUndo(withTarget: model) { model in model.putBack(receipts) }
                undoManager.setActionName("Move to Trash")
            }
        }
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
