// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HarvesterCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "HarvesterCore", targets: ["HarvesterCore"])],
    dependencies: [
        .package(url: "https://github.com/scinfu/SwiftSoup.git", exact: "2.13.9"),
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.20"),
    ],
    targets: [
        .target(name: "HarvesterCore", dependencies: ["SwiftSoup", "ZIPFoundation"]),
        .testTarget(name: "HarvesterCoreTests", dependencies: ["HarvesterCore", "ZIPFoundation"]),
    ]
)
