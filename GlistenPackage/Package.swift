// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GlistenPackage",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "GlistenCore", targets: ["GlistenCore"]),
    ],
    targets: [
        .target(
            name: "GlistenCore"
        ),
        .testTarget(
            name: "GlistenCoreTests",
            dependencies: ["GlistenCore"]
        ),
    ]
)
