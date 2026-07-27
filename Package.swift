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
        ),
        .executable(
            name: "ActionRecognitionPortableSmoke",
            targets: ["ActionRecognitionPortableSmoke"]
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
        ),
        .executableTarget(
            name: "ActionRecognitionPortableSmoke",
            dependencies: [
                "ActionRecognition",
                "OpenCoreMedia",
                "OpenVision"
            ],
            path: "Tests/Runtime/ActionRecognitionPortableSmoke"
        )
    ],
    swiftLanguageModes: [.v6]
)
