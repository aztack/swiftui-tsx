// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "swiftui-tsx",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "SwiftUITSXCore", targets: ["SwiftUITSXCore"]),
        .library(name: "SwiftUITSXRuntime", targets: ["SwiftUITSXRuntime"]),
        .library(name: "SwiftUITSX", targets: ["SwiftUITSX"]),
        .library(name: "SwiftUITSXPalette", targets: ["SwiftUITSXPalette"])
    ],
    targets: [
        .target(
            name: "SwiftUITSXCore",
            dependencies: []
        ),
        .target(
            name: "SwiftUITSXRuntime",
            dependencies: ["SwiftUITSXCore"],
            resources: [
                .copy("Resources/transpiler.js")
            ]
        ),
        .target(
            name: "SwiftUITSX",
            dependencies: ["SwiftUITSXCore", "SwiftUITSXRuntime"]
        ),
        .target(
            name: "SwiftUITSXPalette",
            dependencies: ["SwiftUITSXCore", "SwiftUITSXRuntime", "SwiftUITSX"]
        ),
        .testTarget(
            name: "SwiftUITSXCoreTests",
            dependencies: ["SwiftUITSXCore"]
        ),
        .testTarget(
            name: "SwiftUITSXRuntimeTests",
            dependencies: ["SwiftUITSXCore", "SwiftUITSXRuntime"]
        ),
        .testTarget(
            name: "SwiftUITSXUITests",
            dependencies: ["SwiftUITSXCore", "SwiftUITSXRuntime", "SwiftUITSX", "SwiftUITSXPalette"]
        )
    ]
)
