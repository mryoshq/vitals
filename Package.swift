// swift-tools-version: 6.0
import PackageDescription

let swift5Settings: [SwiftSetting] = [
    .swiftLanguageMode(.v5)
]

let package = Package(
    name: "Vitals",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Vitals", targets: ["Vitals"]),
        .executable(name: "vitals-smc-helper", targets: ["VitalsSMCHelper"])
    ],
    targets: [
        .target(
            name: "CVitalsBridge",
            path: "CVitalsBridge",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedLibrary("IOReport"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("Foundation")
            ]
        ),
        .target(
            name: "SMC",
            path: "SMC",
            swiftSettings: swift5Settings,
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        ),
        .target(
            name: "Kit",
            dependencies: ["SMC"],
            path: "Kit",
            swiftSettings: swift5Settings,
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("IOKit"),
                .linkedFramework("Metal"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .target(
            name: "CPU",
            dependencies: ["Kit", "CVitalsBridge"],
            path: "Modules/CPU",
            resources: [.copy("config.plist")],
            swiftSettings: swift5Settings
        ),
        .target(
            name: "GPU",
            dependencies: ["Kit", "CVitalsBridge"],
            path: "Modules/GPU",
            resources: [.copy("config.plist")],
            swiftSettings: swift5Settings
        ),
        .target(
            name: "RAM",
            dependencies: ["Kit"],
            path: "Modules/RAM",
            resources: [.copy("config.plist")],
            swiftSettings: swift5Settings
        ),
        .target(
            name: "Disk",
            dependencies: ["Kit", "CVitalsBridge"],
            path: "Modules/Disk",
            resources: [.copy("config.plist")],
            swiftSettings: swift5Settings
        ),
        .target(
            name: "Sensors",
            dependencies: ["Kit", "CVitalsBridge"],
            path: "Modules/Sensors",
            resources: [.copy("config.plist")],
            swiftSettings: swift5Settings
        ),
        .target(
            name: "Net",
            dependencies: ["Kit"],
            path: "Modules/Net",
            resources: [.copy("config.plist")],
            swiftSettings: swift5Settings
        ),
        .target(
            name: "Battery",
            dependencies: ["Kit"],
            path: "Modules/Battery",
            resources: [.copy("config.plist")],
            swiftSettings: swift5Settings
        ),
        .target(
            name: "Bluetooth",
            dependencies: ["Kit"],
            path: "Modules/Bluetooth",
            resources: [.copy("config.plist")],
            swiftSettings: swift5Settings
        ),
        .target(
            name: "Clock",
            dependencies: ["Kit"],
            path: "Modules/Clock",
            resources: [.copy("config.plist")],
            swiftSettings: swift5Settings
        ),
        .executableTarget(
            name: "Vitals",
            dependencies: [
                "Kit",
                "CPU",
                "GPU",
                "RAM",
                "Disk",
                "Sensors",
                "Net",
                "Battery",
                "Bluetooth",
                "Clock"
            ],
            path: "Vitals",
            exclude: ["Resources"],
            swiftSettings: swift5Settings
        ),
        .executableTarget(
            name: "VitalsSMCHelper",
            dependencies: ["SMC"],
            path: "VitalsSMCHelper",
            swiftSettings: swift5Settings,
            linkerSettings: [
                .linkedFramework("Security")
            ]
        ),
        .testTarget(
            name: "VitalsTests",
            dependencies: ["Kit", "SMC", "Disk", "RAM", "Bluetooth", "Sensors"],
            path: "Tests",
            exclude: ["SMC.swift"],
            swiftSettings: swift5Settings
        )
    ]
)
