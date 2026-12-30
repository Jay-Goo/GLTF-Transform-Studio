// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GLTFTransformStudio",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "GLTFTransformStudio", targets: ["GLTFTransformMac"])
    ],
    targets: [
        .executableTarget(
            name: "GLTFTransformMac",
            path: "Sources/GLTFTransformMac"
        ),
        .testTarget(
            name: "GLTFTransformMacTests",
            dependencies: ["GLTFTransformMac"],
            path: "Tests/GLTFTransformMacTests"
        )
    ]
)
