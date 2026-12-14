// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpecsCore",
    products: [.library(name: "SpecsCore", targets: ["SpecsCore"])],
    targets: [
        .target(name: "SpecsCore"),
        .testTarget(name: "SpecsCoreTests", dependencies: ["SpecsCore"])
    ]
)
