// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CaptureKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "CaptureKit", targets: ["CaptureKit"])],
    dependencies: [.package(path: "../MeasureCore")],
    targets: [
        .target(name: "CaptureKit", dependencies: ["MeasureCore"]),
    ]
)
