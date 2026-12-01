// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "camtrace",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "camtrace", path: "Sources/camtrace")
    ]
)
