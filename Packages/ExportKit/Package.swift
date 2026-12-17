// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ExportKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "ExportKit", targets: ["ExportKit"])],
    dependencies: [.package(path: "../MeasureCore")],
    targets: [
        .target(name: "ExportKit", dependencies: ["MeasureCore"]),
        .testTarget(name: "ExportKitTests", dependencies: ["ExportKit"]),
    ]
)
