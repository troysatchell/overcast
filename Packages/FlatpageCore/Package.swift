// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FlatpageCore",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "FlatpageCore",
            targets: ["FlatpageCore"]
        )
    ],
    targets: [
        .target(
            name: "FlatpageCore",
            path: "Sources/FlatpageCore",
            exclude: ["Shaders"]
        ),
        .testTarget(
            name: "FlatpageCoreTests",
            dependencies: ["FlatpageCore"],
            path: "Tests/FlatpageCoreTests"
        )
    ]
)
