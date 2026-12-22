// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RushSDKit",
    platforms: [.iOS(.v17), .macOS(.v14), .watchOS(.v10)],
    products: [
        .library(name: "RushSDKit", targets: ["RushSDKit"]),
    ],
    targets: [
        .target(name: "RushSDKit"),
        .testTarget(
            name: "RushSDKitTests",
            dependencies: ["RushSDKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
