// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OmniBlack",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "OmniBridge", targets: ["OmniBridge"]),
        .library(name: "OmniCore", targets: ["OmniCore"]),
        .library(name: "OmniUI", targets: ["OmniUI"]),
        .executable(name: "omniblackd", targets: ["omniblackd"]),
        .executable(name: "omniblack-watchdog", targets: ["omniblack-watchdog"]),
        .executable(name: "niri-demo", targets: ["niri-demo"])
    ],
    targets: [
        .target(
            name: "OmniBridgeC",
            path: "Sources/OmniBridge",
            exclude: ["ClientResizeBridge.swift"],
            sources: ["OmniBridge.c", "OmniWMLayerCorners.m", "OmniBridge_ClientResize.c"],
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("include")
            ],
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("IOKit"),
                .unsafeFlags(["-F/System/Library/PrivateFrameworks", "-framework", "SkyLight"])
            ]
        ),
        .target(
            name: "OmniBridge",
            dependencies: ["OmniBridgeC"],
            path: "Sources/OmniBridge",
            exclude: ["OmniBridge.c", "OmniWMLayerCorners.m", "OmniBridge_ClientResize.c"],
            sources: ["ClientResizeBridge.swift"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .unsafeFlags(["-strict-concurrency=complete"])
            ]
        ),
        .target(
            name: "OmniCore",
            dependencies: ["OmniBridge"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .unsafeFlags(["-strict-concurrency=complete"]),
                .unsafeFlags(["-O", "-whole-module-optimization"], .when(configuration: .release))
            ]
        ),
        .target(
            name: "OmniUI",
            dependencies: ["OmniCore", "OmniBridge"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .unsafeFlags(["-strict-concurrency=complete"]),
                .unsafeFlags(["-O", "-whole-module-optimization"], .when(configuration: .release))
            ]
        ),
        .executableTarget(
            name: "omniblackd",
            dependencies: ["OmniCore", "OmniUI", "OmniBridge"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .unsafeFlags(["-strict-concurrency=complete"]),
                .unsafeFlags(["-O", "-whole-module-optimization"], .when(configuration: .release))
            ]
        ),
        .executableTarget(
            name: "omniblack-watchdog",
            dependencies: ["OmniCore", "OmniBridge"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .unsafeFlags(["-strict-concurrency=complete"]),
                .unsafeFlags(["-O", "-whole-module-optimization"], .when(configuration: .release))
            ]
        ),
        .executableTarget(
            name: "niri-demo",
            dependencies: ["OmniCore", "OmniUI", "OmniBridge"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .unsafeFlags(["-strict-concurrency=complete"])
            ]
        ),
        .testTarget(
            name: "OmniCoreTests",
            dependencies: ["OmniCore", "OmniUI", "OmniBridge"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .unsafeFlags(["-strict-concurrency=complete"])
            ]
        )
    ]
)
