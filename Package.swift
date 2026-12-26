// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Trackedge",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Trackedge", targets: ["Trackedge"])
    ],
    dependencies: [], // Strictly ZERO third-party dependencies
    targets: [
        .executableTarget(
            name: "Trackedge",
            path: "Sources/Trackedge",
            exclude: ["Info.plist"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("IOKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "TrackedgeTests",
            dependencies: ["Trackedge"],
            path: "Tests/TrackedgeTests"
        )
    ]
)
