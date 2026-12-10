// swift-tools-version: 5.9
import PackageDescription

// MagpieKit: share a link from any app into Magpie and get structured data
// back. The service is Magpie; this package is what a SwiftUI app adds.
let package = Package(
    name: "MagpieKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14), .tvOS(.v17), .watchOS(.v10), .visionOS(.v1)],
    products: [
        .library(name: "MagpieKit", targets: ["MagpieKit"]),
    ],
    targets: [
        .target(name: "MagpieKit", resources: [.process("Resources")]),
        .testTarget(name: "MagpieKitTests", dependencies: ["MagpieKit"]),
    ]
)
