// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "camtrace",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [
        .library(name: "CamTraceKit", targets: ["CamTraceKit"]),
        .executable(name: "camtrace", targets: ["camtrace"]),
    ],
    targets: [
        // The tracer engine: everything the app and the command line share.
        .target(name: "CamTraceKit", path: "Sources/CamTraceKit", resources: [.copy("Fonts")]),
        .executableTarget(name: "camtrace", dependencies: ["CamTraceKit"], path: "Sources/camtrace"),
    ]
)
