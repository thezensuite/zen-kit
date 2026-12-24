// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ZenKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ZenProductEvents", targets: ["ZenProductEvents"]),
        .library(name: "ZenModule", targets: ["ZenModule"]),
        .library(name: "ZenCompatibility", targets: ["ZenCompatibility"]),
        .library(name: "ZenSystem", targets: ["ZenSystem"]),
        .library(name: "ZenUI", targets: ["ZenUI"]),
        .library(name: "ZenSnapshots", targets: ["ZenSnapshots"]),
        .executable(name: "zen-icons", targets: ["ZenIcons"])
    ],
    targets: [
        .target(name: "ZenProductEvents"),
        .testTarget(name: "ZenProductEventsTests", dependencies: ["ZenProductEvents"]),
        .binaryTarget(name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"),
        .target(name: "ZenModule", dependencies: ["ZenSystem", "ZenUI"]),
        .testTarget(name: "ZenModuleTests", dependencies: ["ZenModule", "ZenSystem"]),
        .target(name: "ZenCompatibility"),
        .target(name: "ZenSystem", dependencies: ["Sparkle", "ZenCompatibility"]),
        .target(name: "ZenUI", dependencies: ["ZenSystem", "ZenCompatibility"]),
        .target(name: "ZenSnapshots"),
        .executableTarget(name: "ZenIcons"),
        .executableTarget(name: "ZenGallery", dependencies: ["ZenUI", "ZenSystem", "ZenSnapshots"]),
        .testTarget(name: "ZenCompatibilityTests", dependencies: ["ZenCompatibility"]),
        .testTarget(name: "ZenSystemTests", dependencies: ["ZenSystem"]),
        .testTarget(name: "ZenUITests", dependencies: ["ZenUI", "ZenSnapshots", "ZenSystem"])
    ]
)
