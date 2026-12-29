// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ARdeck",
    platforms: [
        .iOS(.v18),
        .macOS(.v14),
    ],
    products: [
        .library(name: "ARdeckCore", targets: ["ARdeckCore"]),
    ],
    targets: [
        .target(
            name: "ARdeckCore",
            path: "Sources/ARdeckCore"
        ),
        .testTarget(
            name: "ARdeckCoreTests",
            dependencies: ["ARdeckCore"],
            path: "Tests/ARdeckCoreTests"
        ),
    ]
)
