import Foundation
import BranchSpaceModels

/// How much evidence a generated-data name needs before its folder may be cleaned.
public enum GeneratedDataTier: String, Codable, Sendable {
    /// Tier A — dependencies and framework caches, universally regenerated. Must not be tracked by Git.
    case dependenciesAndFrameworkCaches
    /// Tier B — build outputs and other ambiguous names that are source in some projects. Must not be tracked
    /// and must be ignored by the repository, so outside a Git working tree they are never eligible.
    case buildOutputs
}

/// One generated-data name: which folder name it matches (case-insensitively), what it holds, and its tier.
public struct GeneratedDataRule: Equatable, Sendable {
    public let name: String
    public let kind: GeneratedItemKind
    public let tier: GeneratedDataTier

    public init(name: String, kind: GeneratedItemKind, tier: GeneratedDataTier) {
        self.name = name.lowercased()
        self.kind = kind
        self.tier = tier
    }
}

/// The rule table every cleanup decision starts from. Names alone never make a candidate; they only select the
/// top-level entries that `GeneratedDataClassifier` then verifies.
public enum GeneratedDataRules {
    public static let builtIn: [GeneratedDataRule] = [
        GeneratedDataRule(name: "node_modules", kind: .dependencies, tier: .dependenciesAndFrameworkCaches),
        GeneratedDataRule(name: ".next", kind: .cache, tier: .dependenciesAndFrameworkCaches),
        GeneratedDataRule(name: ".nuxt", kind: .cache, tier: .dependenciesAndFrameworkCaches),
        GeneratedDataRule(name: ".svelte-kit", kind: .cache, tier: .dependenciesAndFrameworkCaches),
        GeneratedDataRule(name: ".turbo", kind: .cache, tier: .dependenciesAndFrameworkCaches),
        GeneratedDataRule(name: ".parcel-cache", kind: .cache, tier: .dependenciesAndFrameworkCaches),
        GeneratedDataRule(name: ".vite", kind: .cache, tier: .dependenciesAndFrameworkCaches),
        GeneratedDataRule(name: ".angular", kind: .cache, tier: .dependenciesAndFrameworkCaches),
        GeneratedDataRule(name: "dist", kind: .buildOutput, tier: .buildOutputs),
        GeneratedDataRule(name: "build", kind: .buildOutput, tier: .buildOutputs),
        GeneratedDataRule(name: "out", kind: .buildOutput, tier: .buildOutputs),
        GeneratedDataRule(name: "coverage", kind: .buildOutput, tier: .buildOutputs),
        GeneratedDataRule(name: "storybook-static", kind: .buildOutput, tier: .buildOutputs),
        GeneratedDataRule(name: "tmp", kind: .cache, tier: .buildOutputs),
        GeneratedDataRule(name: ".cache", kind: .cache, tier: .buildOutputs)
    ]

    /// The rule matching `entryName` case-insensitively. Built-in rules win; a user-supplied custom name is always
    /// Tier B, so in a Git working tree it is eligible only when the repository ignores it.
    public static func rule(forEntryName entryName: String, customNames: Set<String> = []) -> GeneratedDataRule? {
        let name = entryName.lowercased()
        if let builtIn = builtIn.first(where: { $0.name == name }) { return builtIn }
        if customNames.contains(where: { $0.lowercased() == name }) {
            return GeneratedDataRule(name: name, kind: .cache, tier: .buildOutputs)
        }
        return nil
    }
}
