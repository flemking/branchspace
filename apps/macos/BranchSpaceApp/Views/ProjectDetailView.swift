import SwiftUI
import BranchSpaceModels
import SafetyEngine

struct ProjectDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            if let project = model.selectedProject {
                VStack(alignment: .leading, spacing: 20) {
                    if model.isScanning {
                        ScanningDetailBanner()
                    }

                    BranchSpaceReveal {
                        ProjectHero(project: project)
                    }

                    BranchSpaceReveal(delay: 0.07) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 360), spacing: 12)], spacing: 12) {
                            BranchSpaceMetricCard(
                                title: "Logical size",
                                value: branchSpaceFormatBytes(project.storageEstimate.logicalBytes),
                                detail: "Files as the project sees them",
                                systemImage: "doc.text",
                                tint: BranchSpacePalette.blue,
                                delay: 0.08
                            )
                            BranchSpaceMetricCard(
                                title: "Allocated",
                                value: branchSpaceFormatBytes(project.storageEstimate.allocatedBytes),
                                detail: "Space currently used on disk",
                                systemImage: "internaldrive",
                                tint: BranchSpacePalette.teal,
                                delay: 0.13
                            )
                            BranchSpaceMetricCard(
                                title: "Rebuildable",
                                value: branchSpaceFormatBytes(project.reclaimableBytes),
                                detail: project.reclaimableBytes > 0 ? "Safe candidates to review" : "No generated data found",
                                systemImage: "sparkles",
                                tint: BranchSpacePalette.purple,
                                delay: 0.18
                            )
                            BranchSpaceMetricCard(
                                title: "Package manager",
                                value: project.packageManager.rawValue,
                                detail: "Lockfile-compatible restore",
                                systemImage: "shippingbox",
                                tint: .orange,
                                delay: 0.23
                            )
                        }
                    }

                    if !project.storageUncertainty.isEmpty {
                        BranchSpaceReveal(delay: 0.12) {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "info.circle.fill")
                                    .foregroundStyle(.orange)
                                Text(project.storageEstimate.recoveryDescription)
                                    .font(.subheadline)
                                    .foregroundStyle(BranchSpacePalette.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(15)
                            .background(.orange.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }

                    BranchSpaceReveal(delay: 0.16) {
                        GeneratedDataCard(project: project)
                    }

                    BranchSpaceReveal(delay: 0.21) {
                        SafetyCard()
                    }

                    BranchSpaceReveal(delay: 0.26) {
                        ProjectActionBar(project: project)
                    }
                }
                .padding(28)
            } else if model.isScanning {
                BranchSpaceLoadingState(
                    title: "Preparing project detail",
                    detail: model.statusMessage,
                    progress: nil,
                    systemImage: "arrow.triangle.branch"
                )
                .frame(maxWidth: .infinity, minHeight: 500)
            } else {
                BranchSpaceEmptyState(
                    title: "Select a project",
                    detail: "Choose a worktree to understand its storage and safety state.",
                    systemImage: "arrow.triangle.branch"
                )
                .frame(maxWidth: .infinity, minHeight: 500)
            }
        }
        .scrollIndicators(.hidden)
        .background(ProjectDetailBackdrop())
    }
}

private struct ProjectHero: View {
    let project: ProjectRecord

    var body: some View {
        BranchSpaceGlassCard(tint: project.state == .dormant ? BranchSpacePalette.purple : BranchSpacePalette.blue) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    BranchSpaceMark(size: 48)
                    identity
                    Spacer(minLength: 12)
                    metadata(alignment: .trailing)
                }

                VStack(alignment: .leading, spacing: 15) {
                    HStack(alignment: .top, spacing: 14) {
                        BranchSpaceMark(size: 44)
                        identity
                    }
                    Divider().opacity(0.34)
                    metadata(alignment: .leading)
                }
            }
            .padding(21)
        }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    repositoryName
                    StateBadge(state: project.state)
                }
                VStack(alignment: .leading, spacing: 8) {
                    repositoryName
                    StateBadge(state: project.state)
                }
            }
            HStack(spacing: 7) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.caption.weight(.semibold))
                Text(project.branchName)
                    .font(.title3.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(BranchSpacePalette.ink.opacity(0.78))
            Text(branchSpaceCompactPath(project.path))
                .font(.caption.monospaced())
                .foregroundStyle(BranchSpacePalette.muted)
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var repositoryName: some View {
        Text(project.repositoryName)
            .font(.system(size: 27, weight: .bold, design: .rounded))
            .foregroundStyle(BranchSpacePalette.ink)
            .lineLimit(1)
            .truncationMode(.middle)
    }

    private func metadata(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 7) {
            Text(project.isGitWorktree ? "Git worktree" : "Local project")
                .font(.caption.weight(.semibold))
                .foregroundStyle(BranchSpacePalette.muted)
            HStack(spacing: 6) {
                Circle()
                    .fill(BranchSpacePalette.teal)
                    .frame(width: 7, height: 7)
                Text(branchSpaceActivity(project.lastSourceActivity))
                    .font(.caption)
                    .foregroundStyle(BranchSpacePalette.muted)
            }
        }
    }
}

private struct ScanningDetailBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
                .tint(BranchSpacePalette.purple)
            Text("Refreshing storage intelligence")
                .font(.caption.weight(.semibold))
                .foregroundStyle(BranchSpacePalette.purple)
            Spacer()
            Text(model.scanProgress?.currentLocation?.lastPathComponent ?? "Scanning locally…")
                .font(.caption)
                .foregroundStyle(BranchSpacePalette.muted)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.purple.opacity(0.08), in: Capsule())
    }
}

private struct GeneratedDataCard: View {
    let project: ProjectRecord

    var body: some View {
        BranchSpaceGlassCard(tint: BranchSpacePalette.purple) {
            VStack(alignment: .leading, spacing: 13) {
                BranchSpaceSectionHeader(
                    title: "What BranchSpace found",
                    subtitle: project.generatedPaths.isEmpty ? "No known generated directories were found." : "These paths can be rebuilt without touching source code.",
                    systemImage: "sparkles"
                )

                if project.generatedPaths.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle")
                            .foregroundStyle(BranchSpacePalette.teal)
                        Text("Nothing is waiting for cleanup here.")
                            .font(.subheadline)
                            .foregroundStyle(BranchSpacePalette.muted)
                    }
                    .padding(.top, 4)
                } else {
                    VStack(spacing: 8) {
                        ForEach(project.generatedPaths, id: \.path) { path in
                            BranchSpaceHoverAction(action: { NSWorkspace.shared.open(path) }) {
                                HStack(spacing: 11) {
                                    Image(systemName: "shippingbox.fill")
                                        .foregroundStyle(BranchSpacePalette.purple)
                                        .frame(width: 28, height: 28)
                                        .background(.purple.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(path.lastPathComponent)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(BranchSpacePalette.ink)
                                        Text("Open generated directory")
                                            .font(.caption)
                                            .foregroundStyle(BranchSpacePalette.muted)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(BranchSpacePalette.muted)
                                }
                                .padding(10)
                                .background(.white.opacity(0.42), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}

private struct SafetyCard: View {
    var body: some View {
        BranchSpaceGlassCard(tint: BranchSpacePalette.teal) {
            VStack(alignment: .leading, spacing: 13) {
                BranchSpaceSectionHeader(
                    title: "Why this is safe",
                    subtitle: "Every cleanup plan is limited to approved generated paths.",
                    systemImage: "checkmark.shield"
                )
                VStack(alignment: .leading, spacing: 10) {
                    SafetyRow(title: "Source code stays untouched", detail: "No source files are candidates.")
                    SafetyRow(title: "Git history and branches stay intact", detail: "The repository boundary is protected.")
                    SafetyRow(title: "Lockfiles and environment files stay intact", detail: "Wake instructions remain reproducible.")
                }
            }
            .padding(20)
        }
    }
}

private struct SafetyRow: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(BranchSpacePalette.teal)
                .font(.subheadline)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BranchSpacePalette.ink)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(BranchSpacePalette.muted)
            }
        }
    }
}

private struct ProjectActionBar: View {
    @Environment(AppModel.self) private var model
    let project: ProjectRecord

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                reviewButton
                openFolderButton
                openTerminalButton
                Spacer()
            }

            VStack(alignment: .leading, spacing: 9) {
                reviewButton
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 9) {
                    openFolderButton
                    openTerminalButton
                }
            }
        }
        .padding(.top, 2)
    }

    private var reviewButton: some View {
        Button {
            model.buildPlan(for: project)
        } label: {
            Label("Review cleanup", systemImage: "sparkles")
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(BranchSpacePalette.purple)
    }

    private var openFolderButton: some View {
        Button {
            model.openProject(project)
        } label: {
            Label("Open folder", systemImage: "folder")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    private var openTerminalButton: some View {
        Button {
            model.openTerminal(project)
        } label: {
            Label("Open terminal", systemImage: "terminal")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}

private struct StateBadge: View {
    let state: ProjectState

    var body: some View {
        BranchSpaceStatusPill(
            state.rawValue.capitalized,
            tint: state == .dormant ? BranchSpacePalette.purple : BranchSpacePalette.teal,
            systemImage: state == .dormant ? "moon.zzz.fill" : "bolt.fill"
        )
    }
}

private struct ProjectDetailBackdrop: View {
    var body: some View {
        ZStack {
            Color(red: 0.992, green: 0.993, blue: 0.998)
            Circle()
                .fill(BranchSpacePalette.blue.opacity(0.055))
                .frame(width: 470, height: 470)
                .blur(radius: 120)
                .offset(x: 330, y: -280)
            Circle()
                .fill(BranchSpacePalette.purple.opacity(0.055))
                .frame(width: 420, height: 420)
                .blur(radius: 110)
                .offset(x: -290, y: 320)
        }
        .allowsHitTesting(false)
    }
}
