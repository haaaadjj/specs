// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ExtractionSpike",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.21")],
    targets: [
        .executableTarget(
            name: "ExtractionSpike",
            dependencies: [.product(name: "ZIPFoundation", package: "ZIPFoundation")]
        )
    ]
)
