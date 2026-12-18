// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SessionLauncher",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "SessionLauncher",
            path: "Sources/SessionLauncher"
        )
    ]
)
