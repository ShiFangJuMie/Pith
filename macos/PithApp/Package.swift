// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PithApp",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .executable(name: "PithApp", targets: ["PithApp"])
    ],
    targets: [
        .executableTarget(
            name: "PithApp",
            path: "Sources/PithApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ImageIO"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        )
    ],
    swiftLanguageModes: [.v5]
)
