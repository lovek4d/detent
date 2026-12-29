// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "detent",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure code: no macOS frameworks. CI builds it on Linux too, to keep it that way.
        .target(name: "ScrollCore"),
        .executableTarget(name: "detent-replay", dependencies: ["ScrollCore"]),
        // Its callbacks come from C on the main run loop, which Swift 6 mode can't see.
        .executableTarget(
            name: "detent-record",
            dependencies: ["ScrollCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "ScrollCoreTests", dependencies: ["ScrollCore"]),
    ]
)
