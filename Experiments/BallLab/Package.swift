// swift-tools-version: 5.10
import PackageDescription

// A leaf package. The store project has no dependency on this directory.
let package = Package(
    name: "DoudouBallLab",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "DoudouBallLab", targets: ["BallLab"]),
        .executable(name: "PointerGuard", targets: ["PointerGuard"]),
    ],
    dependencies: [.package(name: "Wheat", path: "../..")],
    targets: [
        .target(name: "BallSafety"),
        .executableTarget(name: "PointerGuard", dependencies: ["BallSafety"]),
        .executableTarget(name: "BallLab", dependencies: [
            "BallSafety", .product(name: "RedCollarKit", package: "Wheat"),
        ]),
        .testTarget(name: "BallLabTests", dependencies: ["BallSafety", "BallLab"]),
    ]
)
