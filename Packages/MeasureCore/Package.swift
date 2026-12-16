// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MeasureCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "MeasureCore", targets: ["MeasureCore"])],
    targets: [
        .target(name: "MeasureCore"),
        .testTarget(name: "MeasureCoreTests", dependencies: ["MeasureCore"]),
    ]
)
