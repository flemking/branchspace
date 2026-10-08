// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "BranchSpace",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(name: "BranchSpaceModels", targets: ["BranchSpaceModels"]),
        .library(name: "ScannerCore", targets: ["ScannerCore"]),
        .library(name: "GitEngine", targets: ["GitEngine"]),
        .library(name: "StorageEngine", targets: ["StorageEngine"]),
        .library(name: "SafetyEngine", targets: ["SafetyEngine"]),
        .library(name: "BranchSpacePersistence", targets: ["BranchSpacePersistence"]),
        .library(name: "ProServices", targets: ["ProServices"]),
        .library(name: "DeveloperData", targets: ["DeveloperData"]),
        .executable(name: "branchspace", targets: ["BranchSpaceCLI"]),
        .executable(name: "BranchSpaceApp", targets: ["BranchSpaceApp"])
    ],
    dependencies: [
        // Automatic updates for the app, outside the Mac App Store. Only the app target links it.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0")
    ],
    targets: [
        .target(
            name: "BranchSpaceModels",
            path: "packages/shared-models/Sources/BranchSpaceModels"
        ),
        .testTarget(
            name: "BranchSpaceModelsTests",
            dependencies: ["BranchSpaceModels"],
            path: "packages/shared-models/Tests/BranchSpaceModelsTests"
        ),
        .target(
            name: "ScannerCore",
            dependencies: ["BranchSpaceModels", "GitEngine", "StorageEngine", "SafetyEngine"],
            path: "packages/scanner-core/Sources/ScannerCore"
        ),
        .testTarget(
            name: "ScannerCoreTests",
            dependencies: ["ScannerCore", "BranchSpaceModels", "GitEngine", "StorageEngine", "SafetyEngine", "BranchSpaceTestSupport"],
            path: "packages/scanner-core/Tests/ScannerCoreTests"
        ),
        .target(
            name: "GitEngine",
            dependencies: ["BranchSpaceModels"],
            path: "packages/git-engine/Sources/GitEngine"
        ),
        .testTarget(
            name: "GitEngineTests",
            dependencies: ["GitEngine", "BranchSpaceModels", "BranchSpaceTestSupport"],
            path: "packages/git-engine/Tests/GitEngineTests"
        ),
        .target(
            name: "StorageEngine",
            dependencies: ["BranchSpaceModels"],
            path: "packages/storage-engine/Sources/StorageEngine"
        ),
        .testTarget(
            name: "StorageEngineTests",
            dependencies: ["StorageEngine", "BranchSpaceModels"],
            path: "packages/storage-engine/Tests/StorageEngineTests"
        ),
        .target(
            name: "SafetyEngine",
            dependencies: ["BranchSpaceModels", "StorageEngine"],
            path: "packages/safety-engine/Sources/SafetyEngine"
        ),
        .testTarget(
            name: "SafetyEngineTests",
            dependencies: ["SafetyEngine", "BranchSpaceModels"],
            path: "packages/safety-engine/Tests/SafetyEngineTests"
        ),
        .target(
            name: "BranchSpacePersistence",
            dependencies: ["BranchSpaceModels"],
            path: "packages/persistence/Sources/BranchSpacePersistence",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .testTarget(
            name: "BranchSpacePersistenceTests",
            dependencies: ["BranchSpacePersistence", "BranchSpaceModels"],
            path: "packages/persistence/Tests/BranchSpacePersistenceTests"
        ),
        .target(
            name: "ProServices",
            dependencies: ["BranchSpaceModels", "SafetyEngine"],
            path: "packages/pro-services/Sources/ProServices"
        ),
        .testTarget(
            name: "ProServicesTests",
            dependencies: ["ProServices", "BranchSpaceModels", "SafetyEngine"],
            path: "packages/pro-services/Tests/ProServicesTests"
        ),
        // Developer data outside projects: package caches, Xcode, containers, toolchains, AI models and agent data.
        .target(
            name: "DeveloperData",
            dependencies: ["BranchSpaceModels", "StorageEngine", "SafetyEngine"],
            path: "packages/devdata-engine/Sources/DeveloperData"
        ),
        .testTarget(
            name: "DeveloperDataTests",
            dependencies: ["DeveloperData", "StorageEngine", "SafetyEngine", "BranchSpaceModels"],
            path: "packages/devdata-engine/Tests/DeveloperDataTests"
        ),
        // Shared test fixtures. Test targets depend on it; it is deliberately not a product.
        .target(
            name: "BranchSpaceTestSupport",
            path: "packages/test-support/Sources/BranchSpaceTestSupport"
        ),
        .target(
            name: "BranchSpaceCLICore",
            dependencies: ["BranchSpaceModels", "ScannerCore", "SafetyEngine", "BranchSpacePersistence"],
            path: "apps/macos/BranchSpaceCLICore/Sources/BranchSpaceCLICore"
        ),
        .testTarget(
            name: "BranchSpaceCLICoreTests",
            dependencies: ["BranchSpaceCLICore", "BranchSpaceModels", "ScannerCore", "SafetyEngine", "BranchSpacePersistence", "BranchSpaceTestSupport"],
            path: "apps/macos/BranchSpaceCLICore/Tests/BranchSpaceCLICoreTests"
        ),
        .executableTarget(
            name: "BranchSpaceCLI",
            dependencies: ["BranchSpaceCLICore"],
            path: "apps/macos/BranchSpaceCLI"
        ),
        .executableTarget(
            name: "BranchSpaceApp",
            dependencies: [
                "BranchSpaceModels", "GitEngine", "ScannerCore", "SafetyEngine", "BranchSpacePersistence", "ProServices",
                "DeveloperData",
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "apps/macos/BranchSpaceApp",
            exclude: ["Info.plist", "BranchSpaceApp.entitlements", "Resources"]
        ),
        .testTarget(
            name: "BranchSpaceAppTests",
            dependencies: ["BranchSpaceApp", "BranchSpaceModels", "ScannerCore", "SafetyEngine", "BranchSpacePersistence", "ProServices", "DeveloperData"],
            path: "apps/macos/BranchSpaceAppTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
