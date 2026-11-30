// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SysInfoWiFi",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "SysInfoWiFiCore",
            targets: ["SysInfoWiFiCore"]
        ),
        .executable(
            name: "SysInfoWiFi",
            targets: ["SysInfoWiFi"]
        )
    ],
    targets: [
        .target(
            name: "SysInfoWiFiCore",
            linkerSettings: [
                .linkedFramework("CoreWLAN"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("Network"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "SysInfoWiFi",
            dependencies: ["SysInfoWiFiCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "SysInfoWiFiTests",
            dependencies: ["SysInfoWiFiCore"]
        )
    ]
)
