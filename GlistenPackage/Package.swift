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
        .iOS("27.0"),
        .macOS("27.0"),
    ],
    products: [
        .library(name: "GlistenCore", targets: ["GlistenCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/pointfreeco/sqlite-data", from: "1.13.0"),
        .package(url: "https://github.com/pointfreeco/swift-clocks", from: "1.0.0"),
        .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.0.0"),
        .package(url: "https://github.com/pointfreeco/swift-structured-queries", from: "0.39.2"),
    ],
    targets: [
        // The models and the pure calculations. Foundation and StructuredQueries only, with no
        // SQLiteData, SwiftUI, or other Apple-only framework, so it builds and tests on Linux.
        // See "Where a new file goes" in AGENTS.md.
        .target(
            name: "GlistenLogic",
            dependencies: [
                .product(name: "StructuredQueries", package: "swift-structured-queries"),
            ]
        ),
        .target(
            name: "GlistenCore",
            dependencies: [
                "GlistenLogic",
                .product(name: "SQLiteData", package: "sqlite-data"),
                .product(name: "Dependencies", package: "swift-dependencies"),
                .product(name: "Clocks", package: "swift-clocks"),
            ],
            swiftSettings: debugMenuSettings
        ),
        // Fixed dates and calendars for both test targets. Foundation only.
        .target(name: "GlistenTestSupport"),
        .testTarget(
            name: "GlistenLogicTests",
            dependencies: [
                "GlistenLogic",
                "GlistenTestSupport",
            ]
        ),
        .testTarget(
            name: "GlistenCoreTests",
            dependencies: [
                "GlistenCore",
                "GlistenTestSupport",
                .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
            ],
            swiftSettings: debugMenuSettings
        ),
    ]
)

// Linux is for tests only. GlistenCore needs Apple frameworks (SwiftUI, CloudKit, CryptoKit, and
// more), and SwiftPM on Linux links all test targets into one test product. So on Linux the
// package has only the targets that build there, and `swift test` runs GlistenLogicTests.
// See "Linux tests" in AGENTS.md.
#if os(Linux)
let appleOnlyTargets: Set = ["GlistenCore", "GlistenCoreTests"]
package.targets.removeAll { appleOnlyTargets.contains($0.name) }
package.products.removeAll { $0.name == "GlistenCore" }
#endif
