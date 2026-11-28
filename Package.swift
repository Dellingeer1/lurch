// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "spotlight-light",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "SpotlightLightCore",
            targets: ["SpotlightLightCore"]
        ),
        .executable(
            name: "SpotlightLight",
            targets: ["SpotlightLight"]
        ),
    ],
    targets: [
        .target(
            name: "SpotlightLightCore"
        ),
        .executableTarget(
            name: "SpotlightLight",
            dependencies: ["SpotlightLightCore"]
        ),
        .executableTarget(
            name: "CoreChecks",
            dependencies: ["SpotlightLightCore"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
