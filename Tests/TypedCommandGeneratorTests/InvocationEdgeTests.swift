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

@Suite("Invocation edge cases")
struct InvocationEdgeTests {
    @Test func anExtensionFilePassedDirectlyIsIgnored() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))
        try scratch.write("tool-ext.json", #"{"runnable": ["."]}"#)

        let alone = try scratch.generate([scratch.path("tool.json")])
        let both = try scratch.generate([scratch.path("tool.json"), scratch.path("tool-ext.json")])

        #expect(alone == both)
        #expect(alone.contains("struct ToolCommand: OutputCommand, Sendable"))
    }

    @Test func anOptionGivenTwiceTakesTheLastValue() throws {
        let invocation = try GeneratorInvocation.parse([
            "--output-file", "first.swift", "--namespace", "One", "--access", "internal",
            "--output-file", "second.swift", "--namespace", "Two", "--access", "package",
            "a.json",
        ])

        #expect(invocation.outputFile == "second.swift")
        #expect(invocation.options.namespace == "Two")
        #expect(invocation.options.access == .package)
    }

    @Test func theConfigurationRootIsTheNormalizedDirectoryOfTheConfigurationFile() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.makeDirectory("sub")
        try scratch.write("subprocess-commands.json", "{}")
        try scratch.write("tool.json", toolDescription("tool"))

        let invocation = try GeneratorInvocation.parse([
            "--output-file", scratch.path("out.swift"),
            "--config", scratch.path("sub/../subprocess-commands.json"),
            scratch.path("tool.json"),
        ])

        #expect(invocation.configurationRoot == scratch.url.standardizedFileURL.path)
    }

    @Test func inputsAreMatchedAgainstTheConfigurationWhateverTheirSpelling() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.makeDirectory("Commands")
        try scratch.makeDirectory("sub")
        try scratch.write("Commands/alpha.json", toolDescription("alpha"))
        try scratch.write("other.json", toolDescription("beta"))
        try scratch.write("subprocess-commands.json", #"{"include": ["Commands/*.json"]}"#)

        let result = GeneratorInvocation.execute([
            "--output-file", scratch.path("out.swift"),
            "--config", scratch.path("sub/../subprocess-commands.json"),
            scratch.url.path + "/./Commands/alpha.json",
            scratch.path("other.json"),
        ])

        #expect(result == CommandLineResult())
        let source = try String(contentsOfFile: scratch.path("out.swift"), encoding: .utf8)
        #expect(source.contains("struct AlphaCommand"))
        #expect(!source.contains("BetaCommand"))
    }

    @Test func theOrderOfTheInputsDoesNotChangeTheOutput() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("a.json", toolDescription("alpha"))
        try scratch.write("b.json", toolDescription("beta"))

        let forward = try scratch.generate(["a.json", "b.json"].map(scratch.path))
        let backward = try scratch.generate(["b.json", "a.json"].map(scratch.path))

        #expect(forward == backward)
    }
}
