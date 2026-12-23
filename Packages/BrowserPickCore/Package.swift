// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BrowserPickCore",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "BrowserPickCore", targets: ["BrowserPickCore"])
    ],
    targets: [
        .target(
            name: "BrowserPickCore",
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
        .testTarget(
            name: "BrowserPickCoreTests",
            dependencies: ["BrowserPickCore"]
        )
    ]
)
