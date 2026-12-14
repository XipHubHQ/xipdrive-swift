// swift-tools-version:6.0

import PackageDescription

// The SDK depends on nothing but Foundation, so a project that adds it adds no other package.
// What the generator writes into Sources/XipDriveSDK is scripts/generate.sh's; Package.swift is
// the SDK's own.
let package = Package(
    name: "XipDriveSDK",
    platforms: [
        .iOS(.v13),
        .macOS(.v10_15),
        .tvOS(.v13),
        .watchOS(.v6),
    ],
    products: [
        .library(name: "XipDriveSDK", targets: ["XipDriveSDK"]),
    ],
    targets: [
        .target(name: "XipDriveSDK", path: "Sources/XipDriveSDK"),
        // The quickstart, which `swift run Quickstart` runs from a clone. It is no product, so a
        // project that adds the SDK doesn't build it.
        .executableTarget(name: "Quickstart", dependencies: ["XipDriveSDK"], path: "Examples/Quickstart"),
        .testTarget(
            name: "XipDriveSDKTests",
            dependencies: ["XipDriveSDK", "Quickstart"],
            path: "Tests/XipDriveSDKTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
