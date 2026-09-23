#if DEBUG
import SwiftUI
import BranchSpaceModels

private struct DesignSystemGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.xl) {
            HStack(spacing: BSSpacing.s) {
                ForEach(ProjectState.allCases, id: \.self) { StatusBadge(state: $0) }
            }
            HStack(spacing: BSSpacing.l) {
                ForEach(ProjectState.allCases, id: \.self) { StatusBadge(state: $0, style: .inline) }
            }
            HStack(alignment: .center, spacing: BSSpacing.xl) {
                StorageDonut(slices: [
                    DonutSlice(id: "dormant", label: "Dormant", bytes: 18_400_000_000, color: BSColor.accent),
                    DonutSlice(id: "other", label: "Other rebuildable", bytes: 6_000_000_000, color: BSColor.accent.opacity(0.45)),
                    DonutSlice(id: "kept", label: "Kept", bytes: 40_000_000_000, color: BSColor.kept)
                ]) {
                    SizeLabel(bytes: 24_400_000_000, role: .reclaimable).font(.title3.weight(.semibold))
                }
                .frame(width: 160)
                StorageDonut(slices: [], isIndeterminate: true) { Text("Scanning").font(.caption) }
                    .frame(width: 100)
                ScanProgressRing(fraction: 0.4)
                ScanProgressRing(fraction: nil)
            }
            StorageBar(segments: [
                StorageSegment(id: "dormant", label: "Dormant", bytes: 18_400_000_000, color: BSColor.accent),
                StorageSegment(id: "recent", label: "Recent", bytes: 4_000_000_000, color: BSColor.recent),
                StorageSegment(id: "active", label: "Active", bytes: 2_000_000_000, color: BSColor.active)
            ]) { _ in }
            MetricStrip {
                MetricTile(label: "Projects", value: "120")
                MetricTile(label: "Repositories", value: "71")
                MetricTile(label: "Dormant", value: "12", footnote: "18,4 GB to recover")
            }
            PlaceholderRows(count: 3)
        }
        .padding(BSSpacing.xxl)
        .frame(width: 760)
        .tint(BSColor.accent)
    }
}

#Preview("Design system — light") {
    DesignSystemGallery().preferredColorScheme(.light)
}

#Preview("Design system — dark") {
    DesignSystemGallery().preferredColorScheme(.dark)
}
#endif
