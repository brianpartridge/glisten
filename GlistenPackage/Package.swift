// swift-tools-version: 6.0
import PackageDescription

// The debug menu code compiles only when DEBUG_MENU is set. A package target does not see
// the build settings of the app target, so the manifest sets the flag itself. Debug builds
// always get it. ci_scripts/ci_pre_xcodebuild.sh changes this line to true when
// GLISTEN_DEBUG_MENU=YES, so that Release build also gets it. Keep the committed value false.
let debugMenuInRelease = false

let debugMenuSettings: [SwiftSetting] = debugMenuInRelease
    ? [.define("DEBUG_MENU")]
    : [.define("DEBUG_MENU", .when(configuration: .debug))]

let package = Package(
    name: "GlistenPackage",
    platforms: [
        .iOS("26.0"),
        .macOS("26.0"),
    ],
    products: [
        .library(name: "GlistenCore", targets: ["GlistenCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/pointfreeco/sqlite-data", from: "1.0.0"),
        .package(url: "https://github.com/pointfreeco/swift-clocks", from: "1.0.0"),
        .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.0.0"),
        .package(url: "https://github.com/apple/ml-stable-diffusion", from: "1.1.1"),
    ],
    targets: [
        .target(
            name: "GlistenCore",
            dependencies: [
                .product(name: "SQLiteData", package: "sqlite-data"),
                .product(name: "Dependencies", package: "swift-dependencies"),
                .product(name: "Clocks", package: "swift-clocks"),
                .product(name: "StableDiffusion", package: "ml-stable-diffusion"),
            ],
            swiftSettings: debugMenuSettings
        ),
        .testTarget(
            name: "GlistenCoreTests",
            dependencies: [
                "GlistenCore",
                .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
            ],
            swiftSettings: debugMenuSettings
        ),
    ]
)
