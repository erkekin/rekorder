// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Rekorder",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "Rekorder", targets: ["Rekorder"]),
        .executable(name: "rekorder-cli", targets: ["RekorderCLI"]),
        .executable(name: "RekorderWidget", targets: ["RekorderWidget"])
    ],
    targets: [
        .target(
            name: "RekorderCore",
            path: "Sources/RekorderCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AVFoundation")
            ]
        ),
        .executableTarget(
            name: "Rekorder",
            dependencies: ["RekorderCore"],
            path: "Sources/Rekorder",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Accelerate"),
                .linkedFramework("AppKit"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("WidgetKit"),
                .linkedFramework("AppIntents"),
                .linkedFramework("CoreSpotlight")
            ]
        ),
        .executableTarget(
            name: "RekorderCLI",
            dependencies: ["RekorderCore"],
            path: "Sources/RekorderCLI",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "RekorderWidget",
            dependencies: ["RekorderCore"],
            path: "Sources/RekorderWidget",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("WidgetKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppIntents"),
                .linkedFramework("AppKit"),
                .linkedFramework("Foundation"),
                .unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])
            ]
        ),
        .testTarget(
            name: "RekorderTests",
            dependencies: ["Rekorder", "RekorderCore"],
            path: "Tests/RekorderTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
