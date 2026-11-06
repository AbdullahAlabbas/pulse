// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Pulse",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(name: "Pulse", path: "Sources/Pulse")
    ]
)
