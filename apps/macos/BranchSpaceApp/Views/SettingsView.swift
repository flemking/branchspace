import AppKit
import SwiftUI
import ProServices

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var copiedRoot = false

    var body: some View {
        ZStack {
            SettingsBackdrop()

            GeometryReader { proxy in
                let compact = proxy.size.width < 820
                let columns = compact
                    ? [GridItem(.flexible(), spacing: 14)]
                    : [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        BranchSpaceReveal {
                            BranchSpaceSectionHeader(
                                eyebrow: "Preferences",
                                title: "Settings",
                                subtitle: "Keep BranchSpace local, calm, and under your control.",
                                systemImage: "gearshape"
                            )
                        }

                        BranchSpaceReveal(delay: 0.07) {
                            ScanLocationCard(copiedRoot: $copiedRoot)
                        }

                        LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                            BranchSpaceReveal(delay: 0.12) {
                                BranchSpaceGlassCard(tint: BranchSpacePalette.teal) {
                                    VStack(alignment: .leading, spacing: 14) {
                                        BranchSpaceSectionHeader(
                                            title: "Privacy and safety",
                                            subtitle: "The rules that make cleanup explainable and reversible.",
                                            systemImage: "checkmark.shield"
                                        )
                                        VStack(spacing: 11) {
                                            SettingsGuaranteeRow(icon: "wifi.slash", title: "Local only", detail: "Project data and filenames never leave this Mac.", tint: BranchSpacePalette.teal)
                                            SettingsGuaranteeRow(icon: "lock.shield", title: "Source stays protected", detail: "Source, Git history, branches, lockfiles, environment files, and configuration are excluded.", tint: BranchSpacePalette.teal)
                                            SettingsGuaranteeRow(icon: "doc.text.magnifyingglass", title: "Review before change", detail: "Every cleanup produces a visible plan and receipt first.", tint: BranchSpacePalette.teal)
                                        }
                                    }
                                    .padding(20)
                                    .frame(maxWidth: .infinity, alignment: .topLeading)
                                }
                            }

                            BranchSpaceReveal(delay: 0.16) {
                                BranchSpaceGlassCard(tint: BranchSpacePalette.blue) {
                                    VStack(alignment: .leading, spacing: 14) {
                                        BranchSpaceSectionHeader(
                                            title: "Appearance",
                                            subtitle: "A light glass workspace designed for long sessions.",
                                            systemImage: "sun.max"
                                        )
                                        SettingsChoiceRow(title: "Pearl light", detail: "BranchSpace visual theme", selected: true)
                                        SettingsChoiceRow(title: "Motion", detail: "Respects Reduce Motion from macOS", selected: true)
                                    }
                                    .padding(20)
                                    .frame(maxWidth: .infinity, alignment: .topLeading)
                                }
                            }

                            BranchSpaceReveal(delay: 0.20) {
                                BranchSpaceGlassCard(tint: .orange) {
                                    VStack(alignment: .leading, spacing: 14) {
                                        BranchSpaceSectionHeader(
                                            title: "Edition",
                                            subtitle: "Basic is free forever. Pro is a one-time purchase.",
                                            systemImage: "sparkles"
                                        )
                                        ViewThatFits(in: .horizontal) {
                                            HStack {
                                                Text("BranchSpace Basic")
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(BranchSpacePalette.ink)
                                                Spacer()
                                                BranchSpaceStatusPill("Free forever", tint: BranchSpacePalette.teal)
                                            }
                                            VStack(alignment: .leading, spacing: 8) {
                                                Text("BranchSpace Basic")
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(BranchSpacePalette.ink)
                                                BranchSpaceStatusPill("Free forever", tint: BranchSpacePalette.teal)
                                            }
                                        }
                                        Text("Pro unlocks bulk hibernation, smart recommendations, scheduled scans, and one-click Wake.")
                                            .font(.caption)
                                            .foregroundStyle(BranchSpacePalette.muted)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(20)
                                    .frame(maxWidth: .infinity, alignment: .topLeading)
                                }
                            }

                            BranchSpaceReveal(delay: 0.24) {
                                BranchSpaceGlassCard(tint: BranchSpacePalette.purple) {
                                    VStack(alignment: .leading, spacing: 14) {
                                        BranchSpaceSectionHeader(
                                            title: "Desktop shortcuts",
                                            subtitle: "Keep important actions close without leaving the keyboard.",
                                            systemImage: "command"
                                        )
                                        ShortcutRow(keys: ["⌘", "R"], title: "Scan projects", detail: "Refresh the selected root")
                                        ShortcutRow(keys: ["⌘", "⇧", "F"], title: "Choose folder", detail: "Open the local folder picker")
                                    }
                                    .padding(20)
                                    .frame(maxWidth: .infinity, alignment: .topLeading)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 1180, alignment: .leading)
                    .padding(.horizontal, compact ? 18 : 30)
                    .padding(.top, compact ? 20 : 28)
                    .padding(.bottom, 40)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
        }
        .navigationTitle("")
    }
}

private struct ScanLocationCard: View {
    @Environment(AppModel.self) private var model
    @Binding var copiedRoot: Bool

    var body: some View {
        BranchSpaceGlassCard(tint: BranchSpacePalette.purple) {
            VStack(alignment: .leading, spacing: 15) {
                BranchSpaceSectionHeader(
                    title: "Scan location",
                    subtitle: "BranchSpace only scans folders you explicitly choose.",
                    systemImage: "folder"
                )

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        folderDetails
                        Spacer(minLength: 8)
                        accessStatus
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        folderDetails
                        accessStatus
                    }
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 9) {
                        changeFolderButton
                        rootActions
                    }
                    VStack(alignment: .leading, spacing: 9) {
                        changeFolderButton
                        rootActions
                    }
                }
            }
            .padding(20)
        }
    }

    private var folderDetails: some View {
        HStack(spacing: 12) {
            Image(systemName: "externaldrive.fill")
                .foregroundStyle(BranchSpacePalette.purple)
                .frame(width: 34, height: 34)
                .background(.purple.opacity(0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(model.root?.lastPathComponent ?? "No folder selected")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BranchSpacePalette.ink)
                Text(model.root.map(branchSpaceCompactPath) ?? "Choose a project root to begin")
                    .font(.caption.monospaced())
                    .foregroundStyle(BranchSpacePalette.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
        }
    }

    private var accessStatus: some View {
        BranchSpaceStatusPill(
            model.root == nil ? "Not set" : "Access stored",
            tint: model.root == nil ? .orange : BranchSpacePalette.teal
        )
    }

    private var changeFolderButton: some View {
        Button {
            model.chooseRoot()
        } label: {
            Label("Change folder", systemImage: "folder.badge.gearshape")
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(BranchSpacePalette.purple)
    }

    @ViewBuilder
    private var rootActions: some View {
        if let root = model.root {
            HStack(spacing: 9) {
                Button {
                    NSWorkspace.shared.open(root)
                } label: {
                    Label("Open in Finder", systemImage: "arrow.up.right")
                }
                .buttonStyle(.bordered)

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(root.path, forType: .string)
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                        copiedRoot = true
                    }
                } label: {
                    Label(copiedRoot ? "Copied" : "Copy path", systemImage: copiedRoot ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(BranchSpacePalette.blue)
            }
        }
    }
}

private struct SettingsGuaranteeRow: View {
    let icon: String
    let title: String
    let detail: String
    let tint: Color

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BranchSpacePalette.ink)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(BranchSpacePalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct SettingsChoiceRow: View {
    let title: String
    let detail: String
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selected ? BranchSpacePalette.teal : BranchSpacePalette.muted)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BranchSpacePalette.ink)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(BranchSpacePalette.muted)
            }
            Spacer()
        }
    }
}

private struct ShortcutRow: View {
    let keys: [String]
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 11) {
            HStack(spacing: 4) {
                ForEach(keys, id: \.self) { key in
                    Text(key)
                        .font(.caption.weight(.bold).monospaced())
                        .foregroundStyle(BranchSpacePalette.ink)
                        .frame(minWidth: 24, minHeight: 24)
                        .background(.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(.black.opacity(0.07), lineWidth: 1) }
                }
            }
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

private struct SettingsBackdrop: View {
    var body: some View {
        ZStack {
            Color(red: 0.987, green: 0.989, blue: 0.997)
            Circle()
                .fill(BranchSpacePalette.blue.opacity(0.055))
                .frame(width: 500, height: 500)
                .blur(radius: 120)
                .offset(x: -320, y: -260)
            Circle()
                .fill(BranchSpacePalette.purple.opacity(0.055))
                .frame(width: 460, height: 460)
                .blur(radius: 115)
                .offset(x: 350, y: 300)
        }
        .allowsHitTesting(false)
    }
}

private extension ProFeature {
    var title: String {
        switch self {
        case .smartRecommendations: return "Smart recommendations"
        case .bulkHibernation: return "Bulk hibernation"
        case .oneClickWake: return "One-click Wake"
        case .automation: return "Scheduled scans and notifications"
        case .menuBarCompanion: return "Menu bar companion"
        case .agentDetection: return "AI workspace detection"
        }
    }
}
