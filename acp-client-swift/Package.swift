// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "ACPClient",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "ACPClient",
            targets: ["ACPClient"]
        )
    ],
    targets: [
        .target(
            name: "ACPClient",
            path: "Sources/ACPClient"
        ),
        .testTarget(
            name: "ACPClientTests",
            dependencies: ["ACPClient"],
            path: "Tests/ACPClientTests"
        )
    ]
)
