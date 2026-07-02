// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DevAssistWidget",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "DevAssistWidget", targets: ["DevAssistWidget"]),
        .executable(name: "DevAssistCoreChecks", targets: ["DevAssistCoreChecks"]),
        .library(name: "DevAssistCore", targets: ["DevAssistCore"])
    ],
    targets: [
        .target(
            name: "DevAssistCore",
            linkerSettings: [
                .linkedFramework("Security")
            ]
        ),
        .executableTarget(
            name: "DevAssistWidget",
            dependencies: ["DevAssistCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("UserNotifications")
            ]
        ),
        .executableTarget(
            name: "DevAssistCoreChecks",
            dependencies: ["DevAssistCore"]
        )
    ]
)
