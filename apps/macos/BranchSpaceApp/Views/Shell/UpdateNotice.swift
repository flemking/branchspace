import SwiftUI

/// "BranchSpace 1.4 is ready — Restart to Update", in the menu bar window and at the foot of the sidebar. Nothing when
/// there's no update.
struct UpdateNotice: View {
    @Environment(AppModel.self) private var model
    @Environment(Updater.self) private var updater: Updater?

    var body: some View {
        if let updater, let waiting = updater.waiting {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: BSSpacing.s) {
                    title(waiting)
                    Spacer(minLength: BSSpacing.s)
                    button(waiting, updater)
                }
                VStack(alignment: .leading, spacing: BSSpacing.s) {
                    title(waiting)
                    button(waiting, updater)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BSColor.accent.opacity(0.14)))
        }
    }

    private func title(_ waiting: Updater.Waiting) -> some View {
        Text(waiting.title).font(BSType.meta.weight(.semibold)).monospacedDigit().fixedSize()
    }

    private func button(_ waiting: Updater.Waiting, _ updater: Updater) -> some View {
        Button(waiting.action) { updater.installWaiting() }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .fixedSize()
            .disabled(model.isChangingFiles)
            .help(model.isChangingFiles ? "Available once the current cleanup finishes" : waiting.title)
    }
}
