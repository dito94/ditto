// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Clawdio",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Clawdio",
            path: "Sources/Clawdio"
        ),
        // Ditto's ping-guard root helper (a LaunchDaemon, installed by AWDLGuard), shipped in Contents/Helpers.
        .executableTarget(
            name: "DittoAWDLHelper",
            path: "Sources/DittoAWDLHelper"
        ),
    ],
    swiftLanguageModes: [.v5]
)
