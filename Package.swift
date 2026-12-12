// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "tinywhisper",
    platforms: [.macOS("26.0")],
    dependencies: [.package(path: "fstt")],
    targets: [
        .executableTarget(
            name: "tinywhisper",
            dependencies: [.product(name: "Fstt", package: "fstt"), .product(name: "CFstt", package: "fstt")],
            path: "Sources"
        ),
        .testTarget(name: "TinywhisperTests", dependencies: ["tinywhisper"], path: "Tests"),
    ]
)
