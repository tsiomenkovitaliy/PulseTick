// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PulseTickKit",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(name: "Domain", targets: ["Domain"]),
        .library(name: "AuthKit", targets: ["AuthKit"]),
        .library(name: "NetworkKit", targets: ["NetworkKit"]),
        .library(name: "RealtimeKit", targets: ["RealtimeKit"]),
        .library(name: "StorageKit", targets: ["StorageKit"])
    ],
    dependencies: [
        // Позже добавим внешние зависимости (например, Alamofire/GRDB), если решим.
    ],
    targets: [
        .target(
            name: "Domain",
            dependencies: []
        ),
        .target(
            name: "AuthKit",
            dependencies: ["Domain"]
        ),
        .target(
            name: "NetworkKit",
            dependencies: ["AuthKit", "Domain"]
        ),
        .target(
            name: "RealtimeKit",
            dependencies: ["AuthKit", "Domain"]
        ),
        .target(
            name: "StorageKit",
            dependencies: ["Domain"]
        ),

        .testTarget(
            name: "AuthKitTests",
            dependencies: ["AuthKit"]
        ),
        .testTarget(
            name: "RealtimeKitTests",
            dependencies: ["RealtimeKit"]
        )
    ]
)
