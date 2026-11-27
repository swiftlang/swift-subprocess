// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

var dep: [Package.Dependency] = [
    .package(
        url: "https://github.com/apple/swift-system",
        from: "1.5.0"
    )
]

// SystemPackage is only used on non-Apple platforms; Apple platforms use the
// System framework from the SDK (see `#if canImport(System)` in the sources).
let systemPackageDependency: Target.Dependency = .product(
    name: "SystemPackage",
    package: "swift-system",
    condition: .when(platforms: [.linux, .windows, .android, .wasi, .openbsd, .custom("freebsd")])
)

// Enable SubprocessFoundation by default
let defaultTraits: Set<String> = ["SubprocessFoundation"]

let packageSwiftSettings: [SwiftSetting] = [
    .define("SUBPROCESS_ASYNCIO_KQUEUE", .when(platforms: [.macOS, .custom("freebsd"), .openbsd])),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .swiftLanguageMode(.v6),
]

let package = Package(
    name: "swift-subprocess",
    platforms: [.macOS(.v13), .iOS("99.0")],
    products: [
        .library(
            name: "Subprocess",
            targets: ["Subprocess"]
        ),
        .library(
            name: "SubprocessCommands",
            targets: ["SubprocessCommands"]
        ),
        .plugin(
            name: "GenerateTypedCommands",
            targets: ["GenerateTypedCommands"]
        ),
    ],
    traits: [
        "SubprocessFoundation",
        .default(
            enabledTraits: defaultTraits
        ),
    ],
    dependencies: dep,
    targets: [
        .target(
            name: "Subprocess",
            dependencies: [
                "_SubprocessCShims",
                systemPackageDependency,
            ],
            path: "Sources/Subprocess",
            exclude: ["CMakeLists.txt"],
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency"),
                .enableExperimentalFeature("Lifetimes"),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            ] + packageSwiftSettings
        ),
        .target(
            name: "SubprocessCommands",
            dependencies: [
                "Subprocess",
                systemPackageDependency,
            ],
            path: "Sources/SubprocessCommands",
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency"),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            ] + packageSwiftSettings
        ),
        .plugin(
            name: "GenerateTypedCommands",
            capability: .buildTool(),
            dependencies: ["generate-typed-commands"]
        ),
        .executableTarget(
            name: "generate-typed-commands",
            dependencies: [
                "TypedCommandGenerator"
            ],
            path: "Sources/generate-typed-commands",
            swiftSettings: packageSwiftSettings
        ),
        .target(
            name: "TypedCommandGenerator",
            path: "Sources/TypedCommandGenerator",
            swiftSettings: packageSwiftSettings
        ),
        .testTarget(
            name: "TypedCommandGeneratorTests",
            dependencies: [
                "TypedCommandGenerator"
            ],
            resources: [
                .copy("Fixtures")
            ],
            swiftSettings: packageSwiftSettings
        ),
        .testTarget(
            name: "GeneratedCommandsTests",
            dependencies: [
                "Subprocess",
                "SubprocessCommands",
                systemPackageDependency,
            ],
            exclude: ["Stress", "subprocess-commands.json"],
            swiftSettings: packageSwiftSettings,
            plugins: ["GenerateTypedCommands"]
        ),
        .testTarget(
            name: "SubprocessCommandsTests",
            dependencies: [
                "Subprocess",
                "SubprocessCommands",
                systemPackageDependency,
            ],
            swiftSettings: packageSwiftSettings
        ),
        .testTarget(
            name: "SubprocessTests",
            dependencies: [
                "_SubprocessCShims",
                "Subprocess",
                "TestResources",
                systemPackageDependency,
            ],
            swiftSettings: packageSwiftSettings,
            linkerSettings: [
                .linkedLibrary("util", .when(platforms: [.openbsd])) // for openpty
            ]
        ),

        .target(
            name: "TestResources",
            dependencies: [
                systemPackageDependency
            ],
            path: "Tests/TestResources",
            resources: [
                .copy("Resources")
            ],
            swiftSettings: packageSwiftSettings
        ),

        .target(
            name: "_SubprocessCShims",
            path: "Sources/_SubprocessCShims",
            exclude: ["CMakeLists.txt"],
            linkerSettings: [
                // For dlsym, used to detect posix_spawn file actions that some
                // libc versions lack.
                .linkedLibrary("dl", .when(platforms: [.linux, .android]))
            ]
        ),
    ]
)
