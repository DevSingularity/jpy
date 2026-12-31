// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "jpy",
    platforms: [.macOS(.v14)],
    targets: [
        // A fifth smaller than for speed, and as quick. See docs/PERFORMANCE.md.
        .target(name: "JPYKit", swiftSettings: [.unsafeFlags(["-Osize"], .when(configuration: .release))]),
        .executableTarget(name: "jpy", dependencies: ["JPYKit"]),
        .testTarget(name: "JPYKitTests", dependencies: ["JPYKit"]),
    ]
)
