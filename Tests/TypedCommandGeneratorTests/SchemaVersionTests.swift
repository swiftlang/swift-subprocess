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

@Suite("Schema version")
struct SchemaVersionTests {
    @Test func theVersionIsOptionalAndOneIsAccepted() throws {
        _ = try CommandExtensions.decode(from: Data("{}".utf8))
        _ = try CommandExtensions.decode(from: Data(#"{"version": 1}"#.utf8))
        _ = try GeneratorConfiguration.decode(from: Data("{}".utf8))
        _ = try GeneratorConfiguration.decode(from: Data(#"{"version": 1}"#.utf8))
    }

    @Test func aLaterExtensionFileVersionIsAnError() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))
        try scratch.write("tool-ext.json", #"{"version": 2}"#)

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), scratch.path("tool.json")])

        #expect(result.status == 1)
        #expect(result.standardError.contains("tool-ext.json is not valid"))
        #expect(result.standardError.contains("Unsupported version 2; this generator reads version 1"))
        #expect(result.standardError.contains("(at 'version')"))
    }

    @Test func aLaterConfigurationVersionIsAnError() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))
        try scratch.write("subprocess-commands.json", #"{"version": 2}"#)

        let result = GeneratorInvocation.execute([
            "--output-file", scratch.path("out.swift"),
            "--config", scratch.path("subprocess-commands.json"),
            scratch.path("tool.json"),
        ])

        #expect(result.status == 1)
        #expect(result.standardError.contains("subprocess-commands.json is not valid"))
        #expect(result.standardError.contains("Unsupported version 2; this generator reads version 1"))
    }

    @Test func aVersionThatIsNotANumberIsAnError() throws {
        #expect(throws: DecodingError.self) {
            _ = try CommandExtensions.decode(from: Data(#"{"version": "one"}"#.utf8))
        }
        #expect(throws: DecodingError.self) {
            _ = try GeneratorConfiguration.decode(from: Data(#"{"version": "one"}"#.utf8))
        }
    }

    @Test func aVersionOneFileStillGenerates() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))
        try scratch.write("tool-ext.json", #"{"version": 1, "runnable": ["."]}"#)

        let source = try scratch.generate([scratch.path("tool.json")])

        #expect(source.contains("struct ToolCommand"))
    }
}
