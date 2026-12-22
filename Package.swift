// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Widewall",
    platforms: [.macOS(.v26)],
    dependencies: [
        // Pinned to the exact version that was read and checked.
        .package(url: "https://github.com/sindresorhus/DockProgress", exact: "5.1.0"),
    ],
    targets: [
        .target(name: "WidewallCore"),
        .executableTarget(name: "Widewall", dependencies: ["WidewallCore", .product(name: "DockProgress", package: "DockProgress")]),
        .testTarget(name: "WidewallCoreTests", dependencies: ["WidewallCore"], resources: [.copy("Fixtures")]),
    ]
)
