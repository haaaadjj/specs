// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpecsCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "SpecsCore", targets: ["SpecsCore"]),
        .library(name: "SpecsStorage", targets: ["SpecsStorage"])
    ],
    targets: [
        .target(name: "SpecsCore"),
        .target(name: "SpecsStorage", dependencies: ["SpecsCore"], linkerSettings: [.linkedLibrary("sqlite3")]),
        .testTarget(name: "SpecsCoreTests", dependencies: ["SpecsCore"]),
        .testTarget(name: "SpecsStorageTests", dependencies: ["SpecsCore", "SpecsStorage"])
    ]
)
