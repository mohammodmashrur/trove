// swift-tools-version: 6.1
import PackageDescription

/// XcodeGen can't express SPM package traits yet, so this local wrapper pins
/// AetherEngine with the lossless/Atmos-height-channel traits enabled
/// (TrueHD Object Audio, DTS:X, Dolby Vision FEL) and re-exports it, so the
/// app just depends on this package instead of AetherEngine directly.
/// DualLayerDolbyVision is intentionally left off -- upstream docs say it's
/// not recommended for distributed apps; DolbyVisionFelCurves covers Profile 7.
let package = Package(
    name: "AetherEngineKit",
    platforms: [.tvOS(.v18), .iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "AetherEngineKit", targets: ["AetherEngineKit"])
    ],
    dependencies: [
        .package(
            url: "https://github.com/superuser404notfound/AetherEngine",
            exact: "7.70.0",
            traits: ["TrueHDObjectAudio", "DTSXObjectAudio", "DolbyVisionFelCurves", "DolbyVisionStillReshaping"]
        )
    ],
    targets: [
        .target(
            name: "AetherEngineKit",
            dependencies: [.product(name: "AetherEngine", package: "AetherEngine")]
        )
    ]
)
