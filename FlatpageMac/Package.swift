// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FlatpageMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "FlatpageMac", targets: ["FlatpageMac"])
    ],
    dependencies: [
        .package(path: "../Packages/FlatpageCore")
    ],
    targets: [
        .executableTarget(
            name: "FlatpageMac",
            dependencies: [
                .product(name: "FlatpageCore", package: "FlatpageCore")
            ],
            path: "Sources/FlatpageMac",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("IOKit"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("PDFKit"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("Security"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("WebKit")
            ]
        )
    ]
)
