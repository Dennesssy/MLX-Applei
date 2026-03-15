// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "WkNNview",
    platforms: [.macOS(.v15)],
    products: [
        .library(
            name: "WkNNview",
            targets: ["WkNNview"]
        ),
        .executable(
            name: "WkNNviewApp",
            targets: ["WkNNviewApp"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/ml-explore/mlx-swift.git", from: "0.30.0"),
        .package(url: "https://github.com/ml-explore/mlx-swift-lm.git",
                 revision: "bc3c20ef4644c86f2b347debcfe1efe4308712a6"),
        .package(url: "https://github.com/guitaripod/GeminiKit", from: "1.0.0"),
    ],
    targets: [
        .target(
            name: "WkNNview",
            dependencies: [
                .product(name: "GeminiKit", package: "GeminiKit"),
                .product(name: "MLX", package: "mlx-swift"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
            ],
            resources: [],
            linkerSettings: [
                .linkedFramework("Vision"),
                .linkedFramework("LocalAuthentication"),
                .linkedFramework("AuthenticationServices"),
                .linkedFramework("CoreML"),
                .linkedFramework("CoreImage"),
            ]
        ),
        .executableTarget(
            name: "WkNNviewApp",
            dependencies: ["WkNNview"]
        ),
        .testTarget(
            name: "WkNNviewTests",
            dependencies: ["WkNNview"]
        )
    ]
)
