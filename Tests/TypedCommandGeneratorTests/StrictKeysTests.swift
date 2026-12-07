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

@Suite("Unknown keys")
struct StrictKeysTests {
    @Test func aMisspelledExtensionKeyNamesTheFileAndTheKey() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))
        try scratch.write("tool-ext.json", #"{"runable": ["."]}"#)

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), scratch.path("tool.json")])

        #expect(result.status == 1)
        #expect(result.standardError.contains("tool-ext.json is not valid"))
        #expect(result.standardError.contains("Unknown key 'runable'"))
        #expect(result.standardError.contains("(at 'runable')"))
        #expect(result.standardError.contains("runnable"))
    }

    @Test func aMisspelledConfigurationKeyNamesTheFileAndTheKey() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))
        try scratch.write("subprocess-commands.json", #"{"includHidden": true}"#)

        let result = GeneratorInvocation.execute([
            "--output-file", scratch.path("out.swift"),
            "--config", scratch.path("subprocess-commands.json"),
            scratch.path("tool.json"),
        ])

        #expect(result.status == 1)
        #expect(result.standardError.contains("subprocess-commands.json is not valid"))
        #expect(result.standardError.contains("Unknown key 'includHidden'"))
    }

    @Test func aMisspelledKeyInAnArgumentsEntryIsAnError() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))
        try scratch.write("tool-ext.json", #"{"arguments": [{"path": "a", "tpye": "file"}]}"#)

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), scratch.path("tool.json")])

        #expect(result.status == 1)
        #expect(result.standardError.contains("Unknown key 'tpye'"))
    }

    @Test func aMisspelledKeyInASubcommandEntryIsAnError() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))
        try scratch.write("tool-ext.json", #"{"subcommands": {"build": {"file": "x.json", "abstrct": "y"}}}"#)

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), scratch.path("tool.json")])

        #expect(result.status == 1)
        #expect(result.standardError.contains("Unknown key 'abstrct'"))
    }

    @Test func everyDefinedKeyIsStillAccepted() throws {
        let extensions = #"""
            {"arguments": [{"path": "a", "type": "file", "style": "equals", "name": "n"}],
             "runnable": ["."], "output": ["."], "commands": ["x"],
             "subcommands": {"b": {"file": "b.json", "abstract": "A", "shouldDisplay": false}}}
            """#
        _ = try CommandExtensions.decode(from: Data(extensions.utf8))

        let configuration = #"""
            {"namespace": "N", "access": "public", "declareNamespace": false, "includeHidden": true,
             "include": ["*.json"], "exclude": ["x.json"], "commands": {"t": ["a"]}}
            """#
        _ = try GeneratorConfiguration.decode(from: Data(configuration.utf8))
    }

    @Test func aFileThatIsNotAToolDescriptionSuggestsExcludingIt() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("fixture.json", "this is not a tool description")

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), scratch.path("fixture.json")])

        #expect(result.status == 1)
        #expect(result.standardError.contains("fixture.json is not valid"))
        #expect(result.standardError.contains("\"exclude\""))
        #expect(result.standardError.contains("subprocess-commands.json"))
    }

    @Test func anExtensionOrConfigurationErrorDoesNotSuggestExcluding() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))
        try scratch.write("tool-ext.json", #"{"runnable": 5}"#)
        try scratch.write("subprocess-commands.json", #"{"include": 5}"#)

        let extensionResult = GeneratorInvocation.execute([
            "--output-file", scratch.path("out.swift"), scratch.path("tool.json"),
        ])
        #expect(extensionResult.status == 1)
        #expect(!extensionResult.standardError.contains("add it to"))

        try Data(#"{"serializationVersion": 0, "command": {"commandName": "tool"}}"#.utf8)
            .write(to: scratch.url.appendingPathComponent("tool-ext.json"))
        let configurationResult = GeneratorInvocation.execute([
            "--output-file", scratch.path("out.swift"),
            "--config", scratch.path("subprocess-commands.json"),
            scratch.path("tool.json"),
        ])
        #expect(configurationResult.status == 1)
        #expect(!configurationResult.standardError.contains("add it to"))
    }
}
