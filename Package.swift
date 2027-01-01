// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "tributaries-camera",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "CameraComponent", targets: ["CameraComponent"]),
        .executable(name: "tributaries-camera", targets: ["CameraApp"]),
    ],
    dependencies: [
        // The protocol: serving, registering, subscribing. It brings the generated
        // protocol code from the Buf Schema Registry, which
        // .swiftpm/configuration/registries.json tells SwiftPM how to find.
        .package(url: "https://github.com/nklein/tributaries-swift-kit.git", branch: "develop"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.6.0"),
    ],
    targets: [
        // Geometry, head centers, and tracking. No UI, no gRPC, no camera.
        .target(name: "CameraCore"),
        // The component: its spec, the capture, the detection, and its view.
        .target(
            name: "CameraComponent",
            dependencies: [
                "CameraCore",
                .product(name: "TributariesKit", package: "tributaries-swift-kit"),
                .product(name: "TributariesUI", package: "tributaries-swift-kit"),
            ]
        ),
        // The standalone app: the command line, and a window per instance.
        .executableTarget(
            name: "CameraApp",
            dependencies: [
                "CameraComponent",
                .product(name: "TributariesKit", package: "tributaries-swift-kit"),
                .product(name: "TributariesUI", package: "tributaries-swift-kit"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "Logging", package: "swift-log"),
            ]
        ),
        .testTarget(name: "CameraCoreTests", dependencies: ["CameraCore"]),
        .testTarget(name: "CameraComponentTests", dependencies: [
            "CameraComponent", "CameraCore",
            .product(name: "TributariesKit", package: "tributaries-swift-kit"),
            .product(name: "TributariesUI", package: "tributaries-swift-kit"),
        ]),
    ]
)
