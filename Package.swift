// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "ActionRecognition",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "ActionRecognition",
            targets: ["ActionRecognition"]
        )
    ],
    dependencies: [
        .package(
            url: "https://github.com/1amageek/OpenCoreMedia.git",
            branch: "main"
        ),
        .package(
            url: "https://github.com/1amageek/OpenVision.git",
            branch: "main"
        )
    ],
    targets: [
        .target(
            name: "ActionRecognition",
            dependencies: ["OpenCoreMedia", "OpenVision"]
        ),
        .testTarget(
            name: "ActionRecognitionTests",
            dependencies: ["ActionRecognition", "OpenVision"]
        )
    ],
    swiftLanguageModes: [.v6]
)
