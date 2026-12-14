// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpecsCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "SpecsCore", targets: ["SpecsCore"]),
        .library(name: "SpecsStorage", targets: ["SpecsStorage"])
    ],
    dependencies: [.package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.21")],
    targets: [
        .target(name: "SpecsCore"),
        .target(
            name: "SpecsStorage",
            dependencies: ["SpecsCore", .product(name: "ZIPFoundation", package: "ZIPFoundation")],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .testTarget(name: "SpecsCoreTests", dependencies: ["SpecsCore"]),
        .testTarget(
            name: "SpecsStorageTests",
            dependencies: ["SpecsCore", "SpecsStorage", .product(name: "ZIPFoundation", package: "ZIPFoundation")]
        )
    ]
)
