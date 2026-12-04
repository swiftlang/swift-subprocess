// swift-tools-version: 6.2

import Foundation
import PackageDescription

// A path dependency's identity is its directory name, which differs between
// checkouts, so derive it from this manifest's location: Package.swift sits in
// <root>/Examples/TypedCommands.
let subprocess = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // .../Examples/TypedCommands
    .deletingLastPathComponent() // .../Examples
    .deletingLastPathComponent() // the swift-subprocess checkout
    .lastPathComponent
    .lowercased()

let package = Package(
    name: "TypedCommandsExample",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(path: "../..")
    ],
    targets: [
        .executableTarget(
            name: "Demo",
            dependencies: [
                .product(name: "Subprocess", package: subprocess),
                .product(name: "SubprocessCommands", package: subprocess),
            ],
            // The tool descriptions are inputs to the plugin, not sources or resources.
            exclude: ["Commands", "Other", "subprocess-commands.json"],
            plugins: [
                .plugin(name: "GenerateTypedCommands", package: subprocess)
            ]
        )
    ]
)
