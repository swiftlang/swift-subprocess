//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
//
//===----------------------------------------------------------------------===//

import Foundation
import PackagePlugin

/// Generates typed commands from the tool description JSON files in a target.
///
/// Put `<tool>.json` files (the output of `<tool> --experimental-dump-help`, or
/// hand-written files in the same schema) in the target's directory, optionally
/// with `<tool>-ext.json` files and a `subprocess-commands.json` that selects
/// files and sets the namespace and access level. The plugin passes every tool
/// description it finds to `generate-typed-commands`, which applies the configuration,
/// and declares the extension files and the configuration as inputs too, so editing
/// any of them regenerates the commands.
@main
struct GenerateTypedCommandsPlugin: BuildToolPlugin {
    private static let configurationFileName = "subprocess-commands.json"

    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        guard let target = target as? SourceModuleTarget else { return [] }

        // The plugin scans the directory itself instead of using `target.sourceFiles`,
        // so it doesn't depend on how SwiftPM classifies JSON files.
        guard
            let enumerator = FileManager.default.enumerator(
                at: target.directoryURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
        else { return [] }

        var tools: [URL] = []
        var inputFiles: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "json" {
            if url.lastPathComponent == Self.configurationFileName { continue }
            inputFiles.append(url)
            if !url.lastPathComponent.hasSuffix("-ext.json") {
                tools.append(url)
            }
        }
        guard !tools.isEmpty else { return [] }

        let configuration = target.directoryURL.appendingPathComponent(Self.configurationFileName)
        var arguments: [String] = []
        if FileManager.default.fileExists(atPath: configuration.path) {
            arguments += ["--config", configuration.path]
            inputFiles.append(configuration)
        }

        let output = context.pluginWorkDirectoryURL.appendingPathComponent("GeneratedCommands.swift")
        arguments = ["--output-file", output.path] + arguments + tools.map(\.path).sorted()

        return [
            .buildCommand(
                displayName: "Generating typed commands for \(target.name)",
                executable: try context.tool(named: "generate-typed-commands").url,
                arguments: arguments,
                inputFiles: inputFiles,
                outputFiles: [output]
            )
        ]
    }
}
