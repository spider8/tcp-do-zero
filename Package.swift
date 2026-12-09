// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TCPDoZero",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "TCPCore"),
        .executableTarget(name: "TCPDoZero", dependencies: ["TCPCore"]),
        .testTarget(name: "TCPCoreTests", dependencies: ["TCPCore"]),
    ]
)
