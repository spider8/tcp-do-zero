// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BuildYourTCP",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "TCPCore"),
        .executableTarget(name: "BuildYourTCP", dependencies: ["TCPCore"]),
        .testTarget(name: "TCPCoreTests", dependencies: ["TCPCore"]),
    ]
)
