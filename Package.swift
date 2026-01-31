// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "applei",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "applei", targets: ["AppleI"])
    ],
    dependencies: [
        .package(url: "https://github.com/ml-explore/mlx-swift.git", from: "0.10.0"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.60.0"),
    ],
    targets: [
        .executableTarget(
            name: "AppleI",
            dependencies: [
                .product(name: "MLX", package: "mlx-swift"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "NIO", package: "swift-nio"),
            ],
            path: "Sources"
        )
    ]
)
