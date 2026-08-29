// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CodexKickoff",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "CodexKickoff", targets: ["CodexKickoff"]),
        .executable(name: "CodexKickoffProbe", targets: ["CodexKickoffProbe"]),
    ],
    targets: [
        .target(name: "CodexKickoffKit"),
        .executableTarget(name: "CodexKickoff", dependencies: ["CodexKickoffKit"]),
        .executableTarget(name: "CodexKickoffProbe", dependencies: ["CodexKickoffKit"]),
        .testTarget(name: "CodexKickoffKitTests", dependencies: ["CodexKickoffKit"]),
    ]
)
