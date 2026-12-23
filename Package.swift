// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TateKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "TateKit", targets: ["TateKit"])],
    targets: [
        .target(name: "TateKit"),
        .testTarget(name: "TateKitTests", dependencies: ["TateKit"], resources: [.copy("Fixtures")]),
    ]
)
