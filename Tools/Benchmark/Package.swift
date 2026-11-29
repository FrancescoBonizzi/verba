// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Benchmark",
    platforms: [.macOS(.v27)],
    dependencies: [
        .package(path: "../../Packages/VerbaKit")
    ],
    targets: [
        .target(name: "BenchmarkCore"),
        .executableTarget(
            name: "verba-bench",
            dependencies: [
                "BenchmarkCore",
                .product(name: "VerbaKit", package: "VerbaKit"),
            ]
        ),
        .testTarget(name: "BenchmarkCoreTests", dependencies: ["BenchmarkCore"]),
    ]
)
