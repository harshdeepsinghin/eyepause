// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "EyePause",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "EyePause", targets: ["EyePause"]),
        .library(name: "EyePauseCore", targets: ["EyePauseCore"]),
    ],
    targets: [
        .target(name: "EyePauseCore"),
        .executableTarget(name: "EyePause", dependencies: ["EyePauseCore"]),
        .testTarget(name: "EyePauseCoreTests", dependencies: ["EyePauseCore"]),
    ]
)
