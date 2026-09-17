// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KasaneCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "KasaneCore", targets: ["KasaneCore"]),
    ],
    targets: [
        .target(name: "KasaneCore"),
        .testTarget(name: "KasaneCoreTests", dependencies: ["KasaneCore"]),
    ]
)
