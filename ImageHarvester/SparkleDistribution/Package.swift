// swift-tools-version: 6.0
import PackageDescription

// The vendor's SwiftPM archive contains both the framework and matching release tools.
let package = Package(
    name: "SparkleDistribution",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "MacUpdates", targets: ["MacUpdates"])],
    targets: [
        .target(
            name: "MacUpdates",
            dependencies: [.target(name: "Sparkle", condition: .when(platforms: [.macOS]))]
        ),
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.2/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "0510ce38ba0f7404ea1898c90eb6126990f995fca74e6d0e6145651e5896fa68"
        )
    ]
)
