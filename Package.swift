// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Kapow",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "Kapow", path: "Sources/Kapow"),
    ]
)
