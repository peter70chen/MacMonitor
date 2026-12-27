// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MBPServerMonitor",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MonitorCore", targets: ["MonitorCore"]),
        .executable(name: "MBPServerMonitor", targets: ["MBPServerMonitor"])
    ],
    targets: [
        .target(
            name: "CShims",
            path: "Sources/CShims",
            publicHeadersPath: "include"
        ),
        .target(
            name: "MonitorCore",
            dependencies: ["CShims"],
            path: "Sources/MonitorCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("CoreGraphics")
            ]
        ),
        .executableTarget(
            name: "MBPServerMonitor",
            dependencies: ["MonitorCore", "CShims"],
            path: "Sources/MBPServerMonitor",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ColorSync")
            ]
        ),
        .testTarget(
            name: "MonitorCoreTests",
            dependencies: ["MonitorCore", "CShims"],
            path: "Tests/MonitorCoreTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .linkedFramework("CoreText")
            ]
        )
    ]
)
