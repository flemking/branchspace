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
    /// Files of which at least one must sit next to the folder, lowercased. Names like `target` or `vendor` are
    /// ordinary folders in many projects; the project file beside them is what says "this is generated".
    /// Empty means the name alone is enough.
    public let requiredMarkers: Set<String>

    public init(name: String, kind: GeneratedItemKind, tier: GeneratedDataTier, requiredMarkers: Set<String> = []) {
        self.name = name.lowercased()
        self.kind = kind
        self.tier = tier
        self.requiredMarkers = Set(requiredMarkers.map { $0.lowercased() })
    }

    /// True when the folder's siblings include one of the marker files (or none are required).
    func isSatisfied(bySiblings siblingNames: Set<String>) -> Bool {
        requiredMarkers.isEmpty || !requiredMarkers.isDisjoint(with: siblingNames)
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
        GeneratedDataRule(name: ".cache", kind: .cache, tier: .buildOutputs),

        // Python: interpreters and tools rewrite these on the next run.
        GeneratedDataRule(name: "__pycache__", kind: .cache, tier: .dependenciesAndFrameworkCaches),
        GeneratedDataRule(name: ".pytest_cache", kind: .cache, tier: .dependenciesAndFrameworkCaches),
        GeneratedDataRule(name: ".mypy_cache", kind: .cache, tier: .dependenciesAndFrameworkCaches),
        GeneratedDataRule(name: ".ruff_cache", kind: .cache, tier: .dependenciesAndFrameworkCaches),
        GeneratedDataRule(name: ".tox", kind: .cache, tier: .dependenciesAndFrameworkCaches),
        GeneratedDataRule(name: ".venv", kind: .dependencies, tier: .buildOutputs,
                          requiredMarkers: ["pyproject.toml", "requirements.txt", "uv.lock", "pipfile", "setup.py"]),

        // Rust, Java, Kotlin: build folders next to the project file that produces them.
        GeneratedDataRule(name: "target", kind: .buildOutput, tier: .buildOutputs, requiredMarkers: ["cargo.toml", "pom.xml"]),
        GeneratedDataRule(name: ".gradle", kind: .cache, tier: .dependenciesAndFrameworkCaches),

        // Swift, Elixir, PHP, iOS, Terraform.
        GeneratedDataRule(name: ".build", kind: .buildOutput, tier: .dependenciesAndFrameworkCaches, requiredMarkers: ["package.swift"]),
        GeneratedDataRule(name: "_build", kind: .buildOutput, tier: .dependenciesAndFrameworkCaches, requiredMarkers: ["mix.exs"]),
        GeneratedDataRule(name: "pods", kind: .dependencies, tier: .buildOutputs, requiredMarkers: ["podfile"]),
        GeneratedDataRule(name: "vendor", kind: .dependencies, tier: .buildOutputs, requiredMarkers: ["composer.json"]),
        GeneratedDataRule(name: ".terraform", kind: .dependencies, tier: .dependenciesAndFrameworkCaches)
    ]

    /// The rule matching `entryName` case-insensitively. Built-in rules win, and apply only when the folder's
    /// `siblingNames` (lowercased names of the entries beside it) include the rule's marker file; a user-supplied
    /// custom name is always Tier B, so in a Git working tree it is eligible only when the repository ignores it.
    public static func rule(forEntryName entryName: String, siblingNames: Set<String>, customNames: Set<String> = []) -> GeneratedDataRule? {
        let name = entryName.lowercased()
        if let builtIn = builtIn.first(where: { $0.name == name }) {
            if builtIn.isSatisfied(bySiblings: siblingNames) { return builtIn }
            // Fall through: a user who named this folder themselves has said it is generated.
        }
        if customNames.contains(where: { $0.lowercased() == name }) {
            return GeneratedDataRule(name: name, kind: .cache, tier: .buildOutputs)
        }
        return nil
    }
}
