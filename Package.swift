// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Rekorder",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "Rekorder", targets: ["Rekorder"])
    ],
    targets: [
        .executableTarget(
            name: "Rekorder",
            path: "Sources/Rekorder",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Accelerate"),
                .linkedFramework("AppKit")
            ]
        ),
        .testTarget(
            name: "RekorderTests",
            dependencies: ["Rekorder"],
            path: "Tests/RekorderTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
