import SwiftUI
import BranchSpaceModels

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false
    @State private var atmospherePhase = false

    var body: some View {
        ZStack {
            OverviewBackdrop(phase: atmospherePhase, reduceMotion: reduceMotion)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    DashboardHeader()
                    StorageHeroCard(model: model, reduceMotion: reduceMotion)

                    HStack(spacing: 14) {
                        OverviewMetric(
                            title: "Projects scanned",
                            value: "\(model.visibleProjectCount)",
                            detail: model.isScanning ? "Updating live" : "Across selected folders",
                            tint: BranchSpacePalette.purple,
                            delay: 0
                        )
                        OverviewMetric(
                            title: "Repositories",
                            value: "\(model.visibleRepositoryCount)",
                            detail: "Grouped by Git root",
                            tint: BranchSpacePalette.teal,
                            delay: 0.08
                        )
                        OverviewMetric(
                            title: "Dormant projects",
                            value: "\(model.dormantCount)",
                            detail: "Ready for review",
                            tint: BranchSpacePalette.blue,
                            delay: 0.16
                        )
                    }

                    if !model.scanIssues.isEmpty {
                        ScanIssueBanner()
                            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    }

                    RecentWorktreesCard(reduceMotion: reduceMotion)
                }
                .padding(.horizontal, 32)
                .padding(.top, 24)
                .padding(.bottom, 42)
                .opacity(isVisible ? 1 : 0)
                .offset(y: isVisible ? 0 : 14)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("")
        .onAppear {
            if reduceMotion {
                isVisible = true
                atmospherePhase = true
            } else {
                withAnimation(.spring(response: 0.72, dampingFraction: 0.86)) {
                    isVisible = true
                }
                atmospherePhase = true
            }
        }
    }
}

private struct DashboardHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Overview")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(BranchSpacePalette.ink)
                HStack(spacing: 7) {
                    Circle()
                        .fill(BranchSpacePalette.teal)
                        .frame(width: 7, height: 7)
                    Text(model.root.map(compactPath) ?? "Choose a project folder to begin")
                        .font(.subheadline)
                        .foregroundStyle(BranchSpacePalette.muted)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button {
                model.chooseRoot()
            } label: {
                Label("Change folder", systemImage: "folder")
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .tint(BranchSpacePalette.purple)
        }
    }
}

private struct StorageHeroCard: View {
    let model: AppModel
    let reduceMotion: Bool

    private var hasMeasuredStorage: Bool {
        model.totalBytes > 0 || model.reclaimableBytes > 0
    }

    var body: some View {
        HStack(spacing: 38) {
            StorageRing(
                reclaimable: model.reclaimableBytes,
                total: model.totalBytes,
                reduceMotion: reduceMotion
            )

            VStack(alignment: .leading, spacing: 12) {
                Text("YOUR DEVELOPMENT STORAGE")
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(BranchSpacePalette.purple)

                Text(heroTitle)
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .foregroundStyle(BranchSpacePalette.ink)
                    .contentTransition(.numericText())

                Text(heroSubtitle)
                    .font(.title3)
                    .foregroundStyle(BranchSpacePalette.ink.opacity(0.74))
                    .fixedSize(horizontal: false, vertical: true)

                Text(model.statusMessage)
                    .font(.subheadline)
                    .foregroundStyle(BranchSpacePalette.muted)
                    .lineLimit(2)

                HStack(spacing: 12) {
                    if model.isScanning {
                        ProgressView()
                            .controlSize(.small)
                            .tint(BranchSpacePalette.purple)
                        Text("Scanning locally…")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BranchSpacePalette.purple)
                    } else {
                        Button(hasMeasuredStorage ? "Review cleanup" : "Choose projects folder") {
                            if hasMeasuredStorage {
                                model.selection = .worktrees
                            } else {
                                model.chooseRoot()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .tint(BranchSpacePalette.purple)

                        if hasMeasuredStorage {
                            Text("Review before anything changes")
                                .font(.caption)
                                .foregroundStyle(BranchSpacePalette.muted)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 28)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.regularMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    .white.opacity(0.62),
                                    Color(red: 0.93, green: 0.98, blue: 1).opacity(0.42),
                                    Color(red: 0.94, green: 0.91, blue: 1).opacity(0.46)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(.white.opacity(0.85), lineWidth: 1)
        }
        .shadow(color: BranchSpacePalette.purple.opacity(0.10), radius: 28, y: 15)
    }

    private var heroTitle: String {
        if model.isScanning, model.visibleProjectCount == 0 {
            return "Finding your projects."
        }
        if hasMeasuredStorage {
            return "Reclaim \(format(model.reclaimableBytes))"
        }
        return "Make room for what’s next."
    }

    private var heroSubtitle: String {
        if model.isScanning {
            return "BranchSpace is understanding your Git roots and measuring rebuildable data."
        }
        if hasMeasuredStorage {
            return "of developer storage without touching source code, Git history, branches, or lockfiles."
        }
        return "Choose a focused development folder to see the space your real projects occupy."
    }

    private func format(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

private struct OverviewMetric: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let value: String
    let detail: String
    let tint: Color
    let delay: Double
    @State private var appeared = false
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(BranchSpacePalette.muted)
                Spacer()
                Circle()
                    .fill(tint.opacity(0.75))
                    .frame(width: 7, height: 7)
            }
            Text(value)
                .font(.system(size: 29, weight: .bold, design: .rounded))
                .foregroundStyle(BranchSpacePalette.ink)
                .contentTransition(.numericText())
            Text(detail)
                .font(.caption)
                .foregroundStyle(BranchSpacePalette.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
        .padding(.horizontal, 18)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.thinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(tint.opacity(hovering ? 0.10 : 0.055))
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(tint.opacity(hovering ? 0.30 : 0.13), lineWidth: 1)
        }
        .shadow(color: tint.opacity(hovering ? 0.13 : 0.045), radius: hovering ? 20 : 10, y: 8)
        .scaleEffect(hovering ? 1.012 : 1)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 12)
        .onHover { isHovering in
            if reduceMotion {
                hovering = isHovering
            } else {
                withAnimation(.easeOut(duration: 0.18)) { hovering = isHovering }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82), value: hovering)
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.spring(response: 0.66, dampingFraction: 0.86).delay(delay)) {
                    appeared = true
                }
            }
        }
    }
}

private struct RecentWorktreesCard: View {
    @Environment(AppModel.self) private var model
    let reduceMotion: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recent worktrees")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(BranchSpacePalette.ink)
                    Text(model.isScanning ? model.statusMessage : model.scanIssues.isEmpty ? "Grouped by repository, with safety states kept visible." : "Valid projects remain available while skipped paths stay visible.")
                        .font(.subheadline)
                        .foregroundStyle(BranchSpacePalette.muted)
                        .lineLimit(1)
                }
                Spacer()
                if !model.projects.isEmpty {
                    Text("\(model.projects.count) found")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(BranchSpacePalette.purple)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 19)

            if model.projects.isEmpty {
                if model.isScanning {
                    ScanningOverviewRows()
                } else {
                    EmptyWorktreesState(reduceMotion: reduceMotion)
                }
            } else {
                WorktreeTableHeader()
                    .padding(.horizontal, 22)
                Divider().opacity(0.42)
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.projects.prefix(7))) { project in
                        WorktreeTableRow(project: project)
                        if project.id != model.projects.prefix(7).last?.id {
                            Divider().opacity(0.32)
                        }
                    }
                }
                .padding(.horizontal, 22)

                HStack {
                    Spacer()
                    Button {
                        model.selection = .worktrees
                    } label: {
                        Label("View all worktrees", systemImage: "chevron.down")
                    }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BranchSpacePalette.blue)
                    Spacer()
                }
                .padding(.vertical, 18)
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(.white.opacity(0.80), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.055), radius: 22, y: 12)
    }
}

private struct ScanIssueBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded = false

    private var hasOnlyStaleWorktrees: Bool {
        !model.scanIssues.isEmpty && model.scanIssues.allSatisfy {
            $0.message.hasPrefix("This Git worktree is no longer present")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: hasOnlyStaleWorktrees ? "arrow.triangle.branch" : "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
                    .frame(width: 36, height: 36)
                    .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(hasOnlyStaleWorktrees ? "Stale Git worktrees skipped" : "Some paths need attention")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(BranchSpacePalette.ink)
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(BranchSpacePalette.muted)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                if let issue = model.scanIssues.first {
                    Text(issue.path.lastPathComponent)
                        .font(.caption.monospaced())
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }

                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.orange)
                        .frame(width: 26, height: 26)
                        .background(.orange.opacity(0.10), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isExpanded ? "Hide scan issue details" : "Show scan issue details")
            }

            if isExpanded {
                Divider()
                    .padding(.top, 13)
                    .padding(.bottom, 11)

                VStack(alignment: .leading, spacing: 9) {
                    ForEach(model.scanIssues.prefix(4)) { issue in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(compactPath(issue.path))
                                .font(.caption.monospaced().weight(.semibold))
                                .foregroundStyle(BranchSpacePalette.ink)
                                .lineLimit(1)
                            Text(issue.message)
                                .font(.caption2)
                                .foregroundStyle(BranchSpacePalette.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if model.scanIssues.count > 4 {
                        Text("And \(model.scanIssues.count - 4) more skipped paths")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 13)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(.orange.opacity(0.22), lineWidth: 1)
        }
    }

    private var summary: String {
        let count = model.scanIssues.count
        if hasOnlyStaleWorktrees {
            return "\(count) Git worktree folder\(count == 1 ? " is" : "s are") gone from disk. No files were changed; the remaining projects are ready to review."
        }
        return "\(count) path\(count == 1 ? " was" : "s were") skipped because it could not be read. Your other projects are still ready to review."
    }
}

private struct ScanningOverviewRows: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                    .tint(BranchSpacePalette.purple)
                Text("Live results will appear as projects are measured.")
                    .font(.subheadline)
                    .foregroundStyle(BranchSpacePalette.muted)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)

            ForEach(0..<4, id: \.self) { index in
                HStack(spacing: 12) {
                    Circle()
                        .fill(BranchSpacePalette.purple.opacity(0.11))
                        .frame(width: 30, height: 30)
                        .overlay {
                            BranchSpaceShimmer(height: 30, cornerRadius: 15)
                        }
                    VStack(alignment: .leading, spacing: 7) {
                        BranchSpaceShimmer(height: 10, cornerRadius: 5)
                            .frame(width: index.isMultiple(of: 2) ? 170 : 130)
                        BranchSpaceShimmer(height: 8, cornerRadius: 4)
                            .frame(width: index.isMultiple(of: 2) ? 220 : 185)
                    }
                    Spacer()
                    BranchSpaceShimmer(height: 9, cornerRadius: 4)
                        .frame(width: 58)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                if index < 3 {
                    Divider().opacity(0.28)
                        .padding(.horizontal, 22)
                }
            }
        }
        .padding(.bottom, 15)
    }
}

private struct WorktreeTableHeader: View {
    var body: some View {
        HStack(spacing: 14) {
            Text("Repository").frame(maxWidth: .infinity, alignment: .leading)
            Text("Branch").frame(width: 160, alignment: .leading)
            Text("Status").frame(width: 92, alignment: .leading)
            Text("Last activity").frame(width: 105, alignment: .leading)
            Text("Size").frame(width: 72, alignment: .trailing)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(BranchSpacePalette.muted)
        .padding(.bottom, 10)
    }
}

private struct WorktreeTableRow: View {
    @Environment(AppModel.self) private var model
    let project: ProjectRecord
    @State private var hovering = false

    var body: some View {
        Button {
            model.selectedProjectID = project.id
            model.selection = .worktrees
        } label: {
            HStack(spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: project.isGitWorktree ? "arrow.triangle.branch" : "folder")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(project.state == .dormant ? BranchSpacePalette.purple : BranchSpacePalette.blue)
                        .frame(width: 30, height: 30)
                        .background(.white.opacity(0.58), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(project.repositoryName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BranchSpacePalette.ink)
                            .lineLimit(1)
                        Text(compactPath(project.path))
                            .font(.caption)
                            .foregroundStyle(BranchSpacePalette.muted)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.caption)
                    Text(project.branchName)
                        .lineLimit(1)
                }
                .frame(width: 160, alignment: .leading)
                .foregroundStyle(BranchSpacePalette.ink.opacity(0.76))

                Text(project.state.rawValue.capitalized)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(project.state == .dormant ? BranchSpacePalette.purple : BranchSpacePalette.teal)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background((project.state == .dormant ? BranchSpacePalette.purple : BranchSpacePalette.teal).opacity(0.11), in: Capsule())
                    .frame(width: 92, alignment: .leading)

                Text(activity)
                    .font(.caption)
                    .foregroundStyle(BranchSpacePalette.muted)
                    .frame(width: 105, alignment: .leading)

                Text(ByteCountFormatter.string(fromByteCount: Int64(project.totalBytes), countStyle: .file))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(BranchSpacePalette.ink.opacity(0.76))
                    .frame(width: 72, alignment: .trailing)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 9)
            .background(hovering ? BranchSpacePalette.purple.opacity(0.055) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering in
            withAnimation(.easeOut(duration: 0.16)) { hovering = isHovering }
        }
    }

    private var activity: String {
        guard project.lastSourceActivity != .distantPast else { return "No activity" }
        return project.lastSourceActivity.formatted(.relative(presentation: .named))
    }
}

private struct EmptyWorktreesState: View {
    @Environment(AppModel.self) private var model
    let reduceMotion: Bool
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(BranchSpacePalette.purple.opacity(0.10))
                    .frame(width: 66, height: 66)
                    .scaleEffect(pulse ? 1.08 : 0.94)
                Image(systemName: model.isScanning ? "magnifyingglass" : "folder.badge.questionmark")
                    .font(.system(size: 25, weight: .medium))
                    .foregroundStyle(BranchSpacePalette.purple)
            }
            Text(model.isScanning ? "Finding repositories…" : "No projects in this folder yet")
                .font(.headline)
                .foregroundStyle(BranchSpacePalette.ink)
            Text(model.isScanning ? model.statusMessage : "Choose a focused folder such as GitHub, Projects, or a repository itself.")
                .font(.subheadline)
                .foregroundStyle(BranchSpacePalette.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            if !model.isScanning {
                Button("Choose another folder") { model.chooseRoot() }
                    .buttonStyle(.borderedProminent)
                    .tint(BranchSpacePalette.purple)
                    .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .onAppear {
            if reduceMotion {
                pulse = true
            } else {
                withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
        }
    }
}

private struct StorageRing: View {
    let reclaimable: UInt64
    let total: UInt64
    let reduceMotion: Bool
    @State private var progress: CGFloat = 0

    private var targetProgress: CGFloat {
        guard total > 0 else { return 0 }
        return min(max(CGFloat(reclaimable) / CGFloat(total), 0), 1)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.black.opacity(0.06), lineWidth: 16)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    AngularGradient(
                        colors: [BranchSpacePalette.purple, BranchSpacePalette.blue, BranchSpacePalette.teal, BranchSpacePalette.purple],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 16, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: BranchSpacePalette.purple.opacity(0.27), radius: 8)
            VStack(spacing: 4) {
                Text(reclaimable == 0 ? "Ready" : format(reclaimable))
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .foregroundStyle(BranchSpacePalette.ink)
                    .contentTransition(.numericText())
                Text("reclaimable")
                    .font(.caption)
                    .foregroundStyle(BranchSpacePalette.muted)
            }
        }
        .frame(width: 194, height: 194)
        .onAppear { animateProgress() }
        .onChange(of: targetProgress) { _, _ in animateProgress() }
    }

    private func animateProgress() {
        if reduceMotion {
            progress = targetProgress
        } else {
            withAnimation(.easeOut(duration: 0.9)) {
                progress = targetProgress
            }
        }
    }

    private func format(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

private struct OverviewBackdrop: View {
    let phase: Bool
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            Color(red: 0.985, green: 0.987, blue: 0.995)
            Circle()
                .fill(BranchSpacePalette.purple.opacity(0.10))
                .frame(width: 520, height: 520)
                .blur(radius: 120)
                .offset(x: phase ? 370 : 330, y: phase ? -240 : -190)
            Circle()
                .fill(BranchSpacePalette.teal.opacity(0.10))
                .frame(width: 440, height: 440)
                .blur(radius: 110)
                .offset(x: phase ? -300 : -250, y: phase ? 330 : 280)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 5.4).repeatForever(autoreverses: true), value: phase)
        .allowsHitTesting(false)
    }
}

private func compactPath(_ url: URL) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
}
