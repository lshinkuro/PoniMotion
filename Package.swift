// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "PoniMotion",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MotionCore"),
        .executableTarget(name: "PoniMotion", dependencies: ["MotionCore"]),
        .testTarget(name: "MotionCoreTests", dependencies: ["MotionCore"]),
    ]
)
