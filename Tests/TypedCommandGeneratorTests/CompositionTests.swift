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

/// A scratch directory holding the files of a driver and its subcommands.
private struct Workspace {
    let url: URL

    init() throws {
        self.url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: self.url, withIntermediateDirectories: true)
    }

    func write(_ name: String, _ contents: String) throws {
        try Data(contents.utf8).write(to: self.url.appendingPathComponent(name))
    }

    func path(_ name: String) -> String {
        self.url.appendingPathComponent(name).path
    }

    func generate(inputs: [String], options: GeneratorOptions = GeneratorOptions()) throws -> String {
        let output = self.path("out.swift")
        try GeneratorInvocation(outputFile: output, options: options, inputs: inputs.map(self.path)).run()
        return try String(contentsOfFile: output, encoding: .utf8)
    }

    func remove() {
        try? FileManager.default.removeItem(at: self.url)
    }
}

private let driver = #"""
    {"serializationVersion": 0,
     "command": {"commandName": "driver", "abstract": "A driver."}}
    """#

private let driverExtension = #"""
    {"subcommands": {
      "build": {"file": "driver-build.json"},
      "pack": {"file": "driver-package.json", "abstract": "Pack things."}
    }}
    """#

/// A subcommand's own dump: it calls itself `driver-build` and doesn't know it is driven.
private let buildDescription = #"""
    {"serializationVersion": 0,
     "command": {
       "commandName": "driver-build",
       "abstract": "Build things.",
       "arguments": [
         {"kind": "option", "valueName": "output", "names": [{"kind": "long", "name": "output"}]},
         {"kind": "positional", "valueName": "source", "isOptional": true}
       ]
     }}
    """#

private let buildExtension = #"""
    {"arguments": [{"path": "output", "type": "file"}], "runnable": ["."]}
    """#

private let packageDescription = #"""
    {"serializationVersion": 0,
     "command": {
       "commandName": "package",
       "abstract": "Package things.",
       "subcommands": [{"commandName": "reset"}, {"commandName": "clean"}]
     }}
    """#

private let allFiles = [
    "driver.json", "driver-ext.json", "driver-build.json", "driver-build-ext.json", "driver-package.json",
]

private func writeDriver(into workspace: Workspace) throws {
    try workspace.write("driver.json", driver)
    try workspace.write("driver-ext.json", driverExtension)
    try workspace.write("driver-build.json", buildDescription)
    try workspace.write("driver-build-ext.json", buildExtension)
    try workspace.write("driver-package.json", packageDescription)
}

private func failure(_ body: () throws -> Void) -> InvocationError? {
    do {
        try body()
        return nil
    } catch let error as InvocationError {
        return error
    } catch {
        return nil
    }
}

@Suite("Driver commands")
struct CompositionTests {
    @Test func subcommandsFromTheirOwnFilesBecomeNestedCommands() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        try writeDriver(into: workspace)

        let source = try workspace.generate(inputs: allFiles)

        for name in ["DriverCommand", "BuildCommand", "PackCommand", "ResetCommand", "CleanCommand"] {
            #expect(source.contains("struct \(name)"), "missing \(name)")
        }
    }

    @Test func theDriverNamesTheSubcommandRegardlessOfWhatTheChildCallsItself() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        try writeDriver(into: workspace)

        let source = try workspace.generate(inputs: allFiles)

        #expect(!source.contains("DriverBuildCommand"))
        #expect(!source.contains("struct PackageCommand"))
    }

    @Test func theDriversMetadataOverridesTheChilds() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        try writeDriver(into: workspace)

        let source = try workspace.generate(inputs: allFiles)

        #expect(source.contains("/// Pack things."))
        #expect(!source.contains("/// Package things."))
        #expect(source.contains("/// Build things."))
    }

    @Test func aChildsExtensionFileMovesUnderItsNewName() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        try writeDriver(into: workspace)

        let source = try workspace.generate(inputs: allFiles)

        #expect(source.contains("case output(FilePath)"))
        #expect(source.contains("struct BuildCommand: OutputCommand, Sendable"))
    }

    @Test func composingIsTheSameAsDescribingTheWholeTreeInOneFile() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        try writeDriver(into: workspace)
        let composed = try workspace.generate(inputs: allFiles)

        let merged = #"""
            {"serializationVersion": 0,
             "command": {
               "commandName": "driver", "abstract": "A driver.",
               "subcommands": [
                 {"commandName": "build", "abstract": "Build things.",
                  "arguments": [
                    {"kind": "option", "valueName": "output", "names": [{"kind": "long", "name": "output"}]},
                    {"kind": "positional", "valueName": "source", "isOptional": true}]},
                 {"commandName": "pack", "abstract": "Pack things.",
                  "subcommands": [{"commandName": "reset"}, {"commandName": "clean"}]}
               ]
             }}
            """#
        try workspace.write("merged.json", merged)
        try workspace.write(
            "merged-ext.json",
            #"{"arguments": [{"path": "build.output", "type": "file"}], "runnable": ["build"]}"#
        )
        let equivalent = try workspace.generate(inputs: ["merged.json", "merged-ext.json"])

        #expect(composed == equivalent)
    }

    @Test func aMissingChildFileIsReportedWithTheDriverTheKeyAndItsPath() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        try workspace.write("driver.json", driver)
        try workspace.write("driver-ext.json", #"{"subcommands": {"build": {"file": "absent.json"}}}"#)

        let error = failure { _ = try workspace.generate(inputs: ["driver.json", "driver-ext.json"]) }

        guard case .subcommandFile(let extensionFile, let subcommand, let file, let reason) = error else {
            Issue.record("Expected a subcommand file error, got \(String(describing: error))")
            return
        }
        #expect(extensionFile.hasSuffix("driver-ext.json"))
        #expect(subcommand == "build")
        #expect(file.hasSuffix("absent.json"))
        #expect(reason.hasPrefix("it can't be read"))
    }

    @Test func descriptionsThatNameEachOtherAreAnError() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        try workspace.write("a.json", #"{"serializationVersion": 0, "command": {"commandName": "a"}}"#)
        try workspace.write("a-ext.json", #"{"subcommands": {"b": {"file": "b.json"}}}"#)
        try workspace.write("b.json", #"{"serializationVersion": 0, "command": {"commandName": "b"}}"#)
        try workspace.write("b-ext.json", #"{"subcommands": {"a": {"file": "a.json"}}}"#)

        let error = failure { _ = try workspace.generate(inputs: ["a.json", "b.json"]) }

        guard case .compositionCycle = error else {
            Issue.record("Expected a cycle error, got \(String(describing: error))")
            return
        }
    }

    @Test func aSelectionInAChildsExtensionFileIsRejected() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        try writeDriver(into: workspace)
        try workspace.write("driver-build-ext.json", #"{"commands": ["x"]}"#)

        let error = failure { _ = try workspace.generate(inputs: allFiles) }

        guard case .selectionInChildExtension = error else {
            Issue.record("Expected a child-selection error, got \(String(describing: error))")
            return
        }
    }

    @Test func theDriversOwnSelectionAppliesToTheComposedTree() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        try writeDriver(into: workspace)
        try workspace.write(
            "driver-ext.json",
            #"""
            {"commands": ["build", "pack.reset"],
             "subcommands": {"build": {"file": "driver-build.json"}, "pack": {"file": "driver-package.json"}}}
            """#
        )

        let source = try workspace.generate(inputs: allFiles)

        #expect(source.contains("struct BuildCommand"))
        #expect(source.contains("struct ResetCommand"))
        #expect(!source.contains("struct CleanCommand"))
    }
}
