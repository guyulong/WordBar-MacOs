// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WordBar",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "WordBar", targets: ["WordBar"])],
    dependencies: [
        .package(url: "https://github.com/open-spaced-repetition/swift-fsrs.git", exact: "6.0.0")
    ],
    targets: [
        .target(
            name: "WordBarCore",
            dependencies: [.product(name: "FSRS", package: "swift-fsrs")],
            resources: [.process("Resources")]
        ),
        .executableTarget(name: "WordBar", dependencies: ["WordBarCore"]),
        .testTarget(name: "WordBarCoreTests", dependencies: ["WordBarCore"]),
        .testTarget(name: "WordBarAppTests", dependencies: ["WordBar", "WordBarCore"])
    ]
)
