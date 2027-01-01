// swift-tools-version: 6.2

import PackageDescription

// Every target uses these.
let settings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("ImmutableWeakCaptures"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .strictMemorySafety(),
    // SwiftPM ignores this where another package depends on this one.
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "axiotypic-swift",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "AxiotypicCausal", targets: ["AxiotypicCausal"]),
        .library(name: "AxiotypicDataFrames", targets: ["AxiotypicDataFrames"]),
        .library(name: "AxiotypicStatistics", targets: ["AxiotypicStatistics"]),
        .library(name: "AxiotypicValues", targets: ["AxiotypicValues"]),
    ],
    targets: [
        .target(name: "AxiotypicCausal", swiftSettings: settings),
        .target(name: "AxiotypicDataFrames", dependencies: ["AxiotypicValues"], swiftSettings: settings),
        .target(name: "AxiotypicStatistics", swiftSettings: settings),
        .target(name: "AxiotypicValues", swiftSettings: settings),
        .testTarget(name: "AxiotypicCausalTests", dependencies: ["AxiotypicCausal"], swiftSettings: settings),
        .testTarget(
            name: "AxiotypicDataFramesTests",
            dependencies: ["AxiotypicDataFrames", "AxiotypicValues"],
            swiftSettings: settings
        ),
        .testTarget(name: "AxiotypicStatisticsTests", dependencies: ["AxiotypicStatistics"], swiftSettings: settings),
        .testTarget(name: "AxiotypicValuesTests", dependencies: ["AxiotypicValues"], swiftSettings: settings),
        .testTarget(
            name: "StudyDesignerTests",
            dependencies: ["AxiotypicCausal", "AxiotypicStatistics"],
            path: "Samples/StudyDesigner",
            exclude: ["App", "UITests", "StudyDesigner.xcodeproj", "README.md"],
            sources: ["Core", "Tests"],
            swiftSettings: settings
        ),
    ],
    swiftLanguageModes: [.v6]
)
