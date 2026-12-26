// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ThumbDock",
    platforms: [.macOS("27.0")],
    products: [.executable(name: "ThumbDock", targets: ["ThumbDock"])],
    targets: [
        .target(name: "ThumbCore"),
        .executableTarget(name: "ThumbDock", dependencies: ["ThumbCore"]),
        .executableTarget(name: "ThumbDockReceiver", dependencies: ["ThumbCore"]),
        .testTarget(name: "ThumbCoreTests", dependencies: ["ThumbCore"])
    ]
)
