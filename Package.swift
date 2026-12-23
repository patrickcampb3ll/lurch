// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Lurch",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "LurchCore"),
        .executableTarget(name: "Lurch", dependencies: ["LurchCore"]),
        .testTarget(name: "LurchCoreTests", dependencies: ["LurchCore"]),
    ]
)
