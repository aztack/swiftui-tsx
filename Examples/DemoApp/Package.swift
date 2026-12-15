// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwiftUITSXDemo",
    platforms: [
        .macOS(.v14)
    ],
    dependencies: [
        .package(path: "../..")
    ],
    targets: [
        .executableTarget(
            name: "SwiftUITSXDemo",
            dependencies: [
                .product(name: "SwiftUITSXCore", package: "swiftui-tsx"),
                .product(name: "SwiftUITSXRuntime", package: "swiftui-tsx"),
                .product(name: "SwiftUITSX", package: "swiftui-tsx"),
                .product(name: "SwiftUITSXPalette", package: "swiftui-tsx")
            ],
            path: ".",
            exclude: [
                "Package.swift"
            ],
            sources: [
                "Sources"
            ],
            resources: [
                .copy("CanvasDashboard.tsx"),
                .copy("CommandPaletteDemo.tsx"),
                .copy("ComponentGallery.tsx")
            ]
        )
    ]
)
