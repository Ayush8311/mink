// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MINK",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MINK", targets: ["MINK"]),
    ],
    targets: [
        // Domain rules, local database and sync. No UI, fully unit-tested.
        .target(
            name: "MINKCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        // The AppKit shell and SwiftUI interface.
        .executableTarget(
            name: "MINK",
            dependencies: ["MINKCore"],
            linkerSettings: [.linkedFramework("Carbon"), .linkedFramework("EventKit")]
        ),
        // Real-server sync check for a dedicated test account (scripts/sync-check.sh).
        .executableTarget(name: "mink-sync-check", dependencies: ["MINKCore"]),
        .testTarget(name: "MINKCoreTests", dependencies: ["MINKCore"]),
    ]
)
