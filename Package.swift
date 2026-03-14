// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "applei",
    platforms: [.macOS("15.0")],
    products: [
        .executable(name: "applei", targets: ["AppleI"])
    ],
    dependencies: [
        .package(url: "https://github.com/ml-explore/mlx-swift.git", from: "0.30.0"),
        .package(url: "https://github.com/ml-explore/mlx-swift-lm.git",
                 revision: "bc3c20ef4644c86f2b347debcfe1efe4308712a6"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.60.0"),
    ],
    targets: [
        .executableTarget(
            name: "AppleI",
            dependencies: [
                .product(name: "MLX", package: "mlx-swift"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "NIO", package: "swift-nio"),
                .product(name: "NIOHTTP1", package: "swift-nio"),
            ],
            path: "Sources",
            exclude: ["Models/GLM4MoELiteFixed.swift"],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("CoreML"),
                .linkedFramework("CoreImage"),
                .linkedFramework("Vision"),
            ]
        )
    ]
)
