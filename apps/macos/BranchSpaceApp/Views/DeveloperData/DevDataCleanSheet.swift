import SwiftUI
import DeveloperData

/// Review, run and result of one Developer Data cleanup. The same four questions as every BranchSpace review, the exact
/// commands, a live log while they run, and the space that actually came back.
struct DevDataCleanSheet: View {
    @Environment(\.dismiss) private var dismiss
    let session: DevDataCleaningSession

    var body: some View {
        VStack(spacing: 0) {
            switch session.state {
            case .review(let blockingReason):
                review(blockingReason: blockingReason)
            case .running:
                running
            case .finished(let freed, let problem):
                finished(freed: freed, problem: problem)
            case .failed(let reason):
                failed(reason)
            }
        }
        .frame(width: 600)
        .frame(minHeight: 420)
        .interactiveDismissDisabled(session.isRunning)
    }

    // MARK: Review

    private func review(blockingReason: String?) -> some View {
        let plan = session.plan
        return VStack(spacing: 0) {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: BSSpacing.xs) {
                        Text(plan.title)
                            .font(.title2.weight(.semibold))
                            .bsRounded()
                        Text(plan.isDocker
                             ? "Up to \(branchSpaceFormatBytes(plan.estimatedBytes)) could come back."
                             : "Up to \(branchSpaceFormatBytes(plan.estimatedBytes)) could come back — what the tool keeps stays.")
                            .foregroundStyle(.secondary)
                    }
                }
                TrustSection(question: .whatChanges) {
                    ForEach(plan.commands, id: \.display) { command in
                        CommandField(command: Self.shortened(command), onCopy: {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(command.display, forType: .string)
                        })
                    }
                    Label(plan.isDocker ? "Permanent: pull or rebuild an image to get it back." : "Permanent: it downloads again when a project needs it.",
                          systemImage: "arrow.down.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                TrustSection(question: .whySafe) {
                    EvidenceRow(evidence: SafetyEvidence(kind: .good, text: plan.whySafe))
                    if let blockingReason {
                        EvidenceRow(evidence: SafetyEvidence(kind: .warning, text: blockingReason))
                    } else {
                        EvidenceRow(evidence: SafetyEvidence(kind: .good, text: "Nothing that uses it is running right now."))
                    }
                }
                TrustSection(question: .untouched) {
                    ForEach(plan.untouched, id: \.self) { item in
                        EvidenceRow(evidence: SafetyEvidence(kind: .good, text: item))
                    }
                }
                TrustSection(question: .restore) {
                    Text(plan.restore).fixedSize(horizontal: false, vertical: true)
                }
            }
            .formStyle(.grouped)
            footer {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if blockingReason != nil {
                    Button("Check Again") { session.recheck() }
                }
                Button(plan.commands.count == 1 && plan.commands[0].arguments.count < 5 ? "Run \(plan.commands[0].display)" : plan.commands.count == 1 ? "Run" : "Run \(plan.commands.count) Commands") { session.run() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(blockingReason != nil)
            }
        }
    }

    // MARK: Running

    private var running: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: BSSpacing.s) {
                ProgressView().controlSize(.small)
                Text("Cleaning \(session.plan.name)…").font(.headline)
            }
            .padding(BSSpacing.l)
            logView
            footer { Spacer() }
        }
    }

    // MARK: Finished

    private func finished(freed: UInt64, problem: String?) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: BSSpacing.m) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(BSColor.active)
                    .symbolEffect(.bounce, value: freed)
                Text(freed > 0 ? "Freed \(branchSpaceFormatBytes(freed))" : "Nothing needed cleaning")
                    .font(.title.weight(.semibold))
                    .bsRounded()
                    .monospacedDigit()
                Text(freed == 0 ? "\(session.plan.name) had nothing that could be removed."
                     : session.plan.isDocker ? "Pull or rebuild an image when you need it again."
                     : "\(session.plan.name) is lighter. What projects need downloads again when they need it.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(BSColor.warning)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 480)
                }
                if session.plan.isDocker {
                    Text("OrbStack and Docker hand freed space back to macOS over a few moments.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(BSSpacing.xxl)
            .frame(maxWidth: .infinity)
            DisclosureGroup("Show log") { logView.frame(height: 160) }
                .padding(.horizontal, BSSpacing.l)
            Spacer(minLength: BSSpacing.l)
            footer {
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func failed(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(reason, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(BSColor.warning)
                .padding(BSSpacing.l)
                .fixedSize(horizontal: false, vertical: true)
            logView
            footer {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
    }

    // MARK: Parts

    private var logView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(session.log.isEmpty ? "The tool's output appears here." : session.log)
                    .font(.caption.monospaced())
                    .foregroundStyle(session.log.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(BSSpacing.m)
                Color.clear.frame(height: 1).id("end")
            }
            .background(.fill.quaternary)
            .onChange(of: session.log) { proxy.scrollTo("end", anchor: .bottom) }
        }
        .frame(minHeight: 200)
    }

    private func footer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: BSSpacing.s) { content() }
            .controlSize(.large)
            .padding(BSSpacing.l)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
    }
}

extension DevDataCleanSheet {
    /// A long command (say, removing 64 images) shortened for reading: 12-character image IDs, the first few, then a
    /// count. Copy still copies the exact command that runs.
    static func shortened(_ command: ToolCommand) -> String {
        let arguments = command.arguments.map { $0.hasPrefix("sha256:") ? String($0.dropFirst("sha256:".count).prefix(12)) : $0 }
        let shown = 8
        guard arguments.count > shown + 2 else { return ([command.executable] + arguments).joined(separator: " ") }
        return ([command.executable] + arguments.prefix(shown)).joined(separator: " ") + " … and \(arguments.count - shown) more"
    }
}
