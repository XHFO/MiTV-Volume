// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "MiTVVolume",
    // Compile against current macOS SDK APIs (Liquid Glass). Runtime still
    // gates NSGlassEffectView with #available(macOS 26, *).
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MiTVVolume", targets: ["MiTVVolume"])
    ],
    targets: [
        .target(name: "VolumeCore"),
        .executableTarget(name: "MiTVVolume", dependencies: ["VolumeCore"]),
        .testTarget(name: "VolumeCoreTests", dependencies: ["VolumeCore"])
    ]
)
