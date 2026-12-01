// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MocapData",
    platforms: [.macOS(.v15)],
    products: [.library(name: "MocapData", targets: ["MocapData"])],
    targets: [
        .target(name: "MocapData"),
        .testTarget(name: "MocapDataTests", dependencies: ["MocapData"])
    ],
    swiftLanguageModes: [.v5]
)
