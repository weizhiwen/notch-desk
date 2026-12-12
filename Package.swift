// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "wtools",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "wtools", path: "Sources/wtools")
    ]
)
