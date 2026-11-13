import Foundation

/// Smart Care: what BranchSpace noticed, from what's already measured.
extension AppModel {
    /// The "Noticed" feed (Smart Care, the sidebar badge, the menu bar's latest insight).
    var careInsights: [CareInsight] {
        let plan = macPlan
        return CareInsights.make(CareInputs(
            free: trends.free,
            dockerCache: trends.dockerCache,
            growth: developerData.growth,
            names: Dictionary(developerData.measurements.map { ($0.id, $0.target.name) }, uniquingKeysWith: { first, _ in first }),
            plan: plan,
            readyBytes: plan.selectedBytes(plan.defaultSelection),
            receipts: receipts
        ))
    }

    /// Runs an insight's one action.
    func perform(_ action: CareInsight.Action) {
        switch action {
        case .freeSpace: openRelief()
        case .myMac: selection = .myMac
        case .plan(let action): perform(action)
        case .activity: selection = .activity
        }
    }
}
