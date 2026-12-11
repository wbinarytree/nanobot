// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NanobotKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "NanobotKit", targets: ["NanobotKit"])],
    targets: [
        .target(name: "NanobotKit"),
        .testTarget(name: "NanobotKitTests", dependencies: ["NanobotKit"]),
    ]
)
