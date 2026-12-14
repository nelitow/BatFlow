// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BatFlow",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "BatFlow",
            targets: ["BatFlow"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")
    ],
    targets: [
        .executableTarget(
            name: "BatFlow",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle")
            ],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Charts"),
                .linkedFramework("Carbon"),
                // Sparkle.framework is embedded in BatFlow.app/Contents/Frameworks.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
            ]
        )
    ]
)
