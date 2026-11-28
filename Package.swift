// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "AgentTracker",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "AgentTracker",
            path: "Sources/AgentTracker",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .testTarget(
            name: "AgentTrackerTests",
            dependencies: ["AgentTracker"],
            path: "Tests/AgentTrackerTests"
        ),
    ]
)
