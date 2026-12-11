// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "MiTVVolume",
    // Compile against current macOS SDK APIs (Liquid Glass). Runtime still
    // gates NSGlassEffectView with #available(macOS 26, *).
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "MiTVVolume", targets: ["MiTVVolume"])
    ],
    targets: [
        .target(
            name: "VolumeCore",
            linkerSettings: [
                .linkedFramework("AppIntents")
            ]
        ),
        .executableTarget(
            name: "MiTVVolume",
            dependencies: ["VolumeCore"],
            linkerSettings: [
                .linkedFramework("WidgetKit"),
                .linkedFramework("AppIntents"),
                .linkedFramework("Network")
            ]
        ),
        .testTarget(name: "VolumeCoreTests", dependencies: ["VolumeCore"])
    ]
)
