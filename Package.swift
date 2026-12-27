// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Wheat",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "RedCollarKit", targets: ["RedCollarKit"]),
        .executable(name: "Wheat", targets: ["Wheat"]),
        .executable(name: "WheatRender", targets: ["WheatRender"]),
        .executable(name: "RedCollar", targets: ["RedCollar"]),
        .executable(name: "RedCollarRender", targets: ["RedCollarRender"])
    ],
    targets: [
        .target(name: "WheatKit", resources: [.copy("Corgi.metal")]),
        .executableTarget(name: "Wheat", dependencies: ["WheatKit"]),
        .executableTarget(name: "WheatRender", dependencies: ["WheatKit"]),
        .testTarget(name: "WheatKitTests", dependencies: ["WheatKit"]),
        .testTarget(name: "WheatUITests", dependencies: ["Wheat","WheatKit"]),
        .target(name: "RedCollarKit", dependencies: ["WheatKit"], resources: [.copy("Portrait.metal")]),
        .executableTarget(name: "RedCollar", dependencies: ["RedCollarKit"]),
        .executableTarget(name: "RedCollarRender", dependencies: ["RedCollarKit"]),
        .testTarget(name: "RedCollarTests", dependencies: ["RedCollarKit", "RedCollar", "WheatKit"])
    ]
)
