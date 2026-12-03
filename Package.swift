// swift-tools-version:6.0
import PackageDescription

// LauncherCore is the launcher core, ported from Voxelium for iOS's VoxeliumCore
// (GPL-3.0). `vxl` is its command-line front end; VoxeliumMac is the SwiftUI app.
// The app itself runs on macOS 14+; the Zink/KosmicKrisp backend needs macOS 26
// on Apple Silicon and is checked at launch (PLAN.md §4).
let package = Package(
    name: "VoxeliumMac",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LauncherCore", targets: ["LauncherCore"]),
        .executable(name: "vxl", targets: ["vxl"]),
        .executable(name: "VoxeliumMac", targets: ["VoxeliumMac"]),
    ],
    targets: [
        .target(name: "LauncherCore"),
        .executableTarget(name: "vxl", dependencies: ["LauncherCore"]),
        // The SwiftUI app; scripts/build-app.sh wraps it in Voxelium.app.
        .executableTarget(name: "VoxeliumMac", dependencies: ["LauncherCore"]),
        .testTarget(
            name: "LauncherCoreTests",
            dependencies: ["LauncherCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
