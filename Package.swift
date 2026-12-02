// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Ledge",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Ledge", targets: ["Ledge"]),
        // Loaded into /usr/bin/perl at runtime to read Now Playing (see NowPlayingService).
        .library(name: "LedgeMediaHelper", type: .dynamic, targets: ["LedgeMediaHelper"]),
    ],
    targets: [
        .executableTarget(
            name: "Ledge",
            path: "Sources/Ledge",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            ]
        ),
        .target(
            name: "LedgeMediaHelper",
            path: "Sources/LedgeMediaHelper",
            linkerSettings: [.linkedFramework("Foundation")]
        ),
        .testTarget(
            name: "LedgeTests",
            dependencies: ["Ledge"],
            path: "Tests/LedgeTests",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ]
)
