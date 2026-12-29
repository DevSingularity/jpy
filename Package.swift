// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "jpy",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "JPYKit"),
        .executableTarget(name: "jpy", dependencies: ["JPYKit"]),
        .testTarget(name: "JPYKitTests", dependencies: ["JPYKit"]),
    ]
)
