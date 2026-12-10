// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "PaperBuddy",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "PaperBuddy", path: "Sources/PaperBuddy")
    ]
)
