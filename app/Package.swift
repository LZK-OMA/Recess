// swift-tools-version: 5.9
import PackageDescription

// Run the same Foundation-only tests without an iOS SDK or simulator.
let package = Package(
    name: "RecessDomain",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "Recess", path: "Recess/Domain"),
        .testTarget(name: "RecessTests", dependencies: ["Recess"], path: "RecessTests")
    ]
)
