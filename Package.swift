// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "CenterNoti",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "CenterNotiCore", targets: ["CenterNotiCore"]),
        .executable(name: "CenterNoti", targets: ["CenterNotiApp"])
    ],
    targets: [
        .target(
            name: "CenterNotiCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "CenterNotiApp",
            dependencies: ["CenterNotiCore"]
        ),
        .testTarget(
            name: "CenterNotiCoreTests",
            dependencies: ["CenterNotiCore"]
        )
    ]
)
