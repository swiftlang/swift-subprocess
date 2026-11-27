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
import Testing
import TypedCommandGenerator

private let toolJSON = #"""
    {"serializationVersion": 0,
     "command": {
       "commandName": "demo",
       "subcommands": [
         {"commandName": "build"},
         {"commandName": "package", "subcommands": [
           {"commandName": "init"},
           {"commandName": "reset"},
           {"commandName": "clean"}]},
         {"commandName": "sdk", "subcommands": [
           {"commandName": "install"},
           {"commandName": "remove"}]}
       ]
     }}
    """#

private func generate(
    selecting commands: [String: [String]] = [:],
    extensions: CommandExtensions = CommandExtensions()
) throws -> String {
    try generateTypedCommands(
        for: [ToolDefinition(info: ToolInfo.decode(from: Data(toolJSON.utf8)), extensions: extensions)],
        options: GeneratorOptions(commands: commands)
    )
}

@Suite("Command selection")
struct SelectionTests {
    private static let everything = [
        "DemoCommand", "BuildCommand", "PackageCommand", "InitCommand", "ResetCommand",
        "CleanCommand", "SdkCommand", "InstallCommand", "RemoveCommand",
    ]

    @Test func withoutASelectionEveryCommandIsGenerated() throws {
        let source = try generate(selecting: [:])
        for name in Self.everything {
            #expect(source.contains("struct \(name)"), "missing \(name)")
        }
    }

    @Test func aSelectedLeafBringsItsContainersButNotItsSiblings() throws {
        let source = try generate(selecting: ["demo": ["build", "package.reset"]])
        for name in ["DemoCommand", "BuildCommand", "PackageCommand", "ResetCommand"] {
            #expect(source.contains("struct \(name)"), "missing \(name)")
        }
        for name in ["InitCommand", "CleanCommand", "SdkCommand", "InstallCommand", "RemoveCommand"] {
            #expect(!source.contains("struct \(name)"), "unexpected \(name)")
        }
    }

    @Test func aSelectedContainerBringsAllItsDescendants() throws {
        let source = try generate(selecting: ["demo": ["package"]])
        for name in ["PackageCommand", "InitCommand", "ResetCommand", "CleanCommand"] {
            #expect(source.contains("struct \(name)"), "missing \(name)")
        }
        for name in ["BuildCommand", "SdkCommand", "InstallCommand"] {
            #expect(!source.contains("struct \(name)"), "unexpected \(name)")
        }
    }

    @Test func aSelectionForAnotherToolHasNoEffect() throws {
        let source = try generate(selecting: ["other": ["build"]])
        for name in Self.everything {
            #expect(source.contains("struct \(name)"), "missing \(name)")
        }
    }

    @Test func aSelectionThatMatchesNothingIsAnError() {
        #expect(throws: GeneratorError.unknownCommand(tool: "demo", path: "packge.reset")) {
            try generate(selecting: ["demo": ["build", "packge.reset"]])
        }
    }

    @Test func anExtensionFileSelectionIsUsedWithoutAConfiguration() throws {
        let source = try generate(extensions: CommandExtensions(commands: ["build"]))
        #expect(source.contains("struct BuildCommand"))
        #expect(!source.contains("struct PackageCommand"))
        #expect(!source.contains("struct SdkCommand"))
    }

    @Test func anExtensionFileSelectionOverridesTheConfiguration() throws {
        let source = try generate(
            selecting: ["demo": ["package"]],
            extensions: CommandExtensions(commands: ["build"])
        )
        #expect(source.contains("struct BuildCommand"))
        #expect(!source.contains("struct PackageCommand"))
    }

    @Test func anEmptyExtensionSelectionGeneratesOnlyTheTool() throws {
        let source = try generate(extensions: CommandExtensions(commands: []))
        #expect(source.contains("struct DemoCommand"))
        #expect(!source.contains("struct BuildCommand"))
    }

    @Test func aTypoInAnExtensionSelectionIsAnError() {
        #expect(throws: GeneratorError.unknownCommand(tool: "demo", path: "packge")) {
            try generate(extensions: CommandExtensions(commands: ["packge"]))
        }
    }

    @Test func theExtensionFileDecodesItsSelection() throws {
        let selected = try CommandExtensions.decode(from: Data(#"{"commands": ["build", "sdk.install"]}"#.utf8))
        #expect(selected.commands == ["build", "sdk.install"])
        #expect(try CommandExtensions.decode(from: Data("{}".utf8)).commands == nil)
    }

    @Test func theExecutablePairsTheSelectionWithItsDescription() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let description = directory.appendingPathComponent("demo.json")
        try Data(toolJSON.utf8).write(to: description)
        try Data(#"{"commands": ["sdk.install"]}"#.utf8).write(to: directory.appendingPathComponent("demo-ext.json"))

        let output = directory.appendingPathComponent("out.swift")
        try GeneratorInvocation(outputFile: output.path, inputs: [description.path]).run()

        let source = try String(contentsOf: output, encoding: .utf8)
        #expect(source.contains("struct InstallCommand"))
        #expect(source.contains("struct SdkCommand"))
        #expect(!source.contains("struct BuildCommand"))
    }

    @Test func theConfigurationDecodesTheSelection() throws {
        let configuration = try GeneratorConfiguration.decode(
            from: Data(#"{"commands": {"swift": ["build", "package.reset"]}}"#.utf8)
        )
        #expect(configuration.commands == ["swift": ["build", "package.reset"]])
        #expect(try GeneratorConfiguration.decode(from: Data("{}".utf8)).commands.isEmpty)
    }

    @Test func theInvocationTakesTheSelectionFromTheConfiguration() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let configuration = directory.appendingPathComponent("subprocess-commands.json")
        try Data(#"{"commands": {"demo": ["build"]}}"#.utf8).write(to: configuration)

        let invocation = try GeneratorInvocation.parse([
            "--output-file", "out.swift", "--config", configuration.path, "demo.json",
        ])
        #expect(invocation.options.commands == ["demo": ["build"]])
    }
}
