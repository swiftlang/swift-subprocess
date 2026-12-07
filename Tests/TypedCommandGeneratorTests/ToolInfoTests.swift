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

private func fixtureDirectory() -> URL {
    fixturesDirectory()
}

private func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: fixtureDirectory().appendingPathComponent(name))
}

@Suite("ToolInfo model")
struct ToolInfoTests {
    @Test func decodesNestedSubcommandsAndArguments() throws {
        let info = try ToolInfo.decode(from: fixture("lipo.json"))

        #expect(info.command.commandName == "lipo")
        #expect(info.command.arguments.count == 1)

        let input = try #require(info.command.arguments.first)
        #expect(input.kind == .positional)
        #expect(input.valueName == "input_file")
        #expect(input.isRepeating)
        #expect(!input.isOptional)

        let create = try #require(info.command.subcommands.first)
        #expect(create.commandName == "-create")
        #expect(create.superCommands == ["lipo"])

        let output = try #require(create.arguments.first)
        #expect(output.kind == .option)
        #expect(output.names.first?.kind == .longWithSingleDash)
        #expect(output.names.first?.name == "output")
    }

    @Test func decodesEveryFixture() throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: fixtureDirectory().path)
            .filter { $0.hasSuffix(".json") && !$0.hasSuffix("-ext.json") }
        #expect(!names.isEmpty)

        for name in names {
            let info = try ToolInfo.decode(from: fixture(name))
            #expect(!info.command.commandName.isEmpty, "\(name) has no command name")
        }
    }

    @Test func rejectsUnsupportedSerializationVersion() {
        let data = Data(#"{"serializationVersion": 1, "command": {"commandName": "x"}}"#.utf8)
        #expect(throws: ToolInfoError.unsupportedSerializationVersion(1)) {
            try ToolInfo.decode(from: data)
        }
    }

    @Test func toleratesMissingOptionalFields() throws {
        let data = Data(
            #"""
            {"serializationVersion": 0,
             "command": {"commandName": "foo",
                         "arguments": [{"kind": "flag", "names": [{"kind": "short", "name": "v"}]}]}}
            """#.utf8
        )
        let info = try ToolInfo.decode(from: data)
        let flag = try #require(info.command.arguments.first)

        #expect(info.command.subcommands.isEmpty)
        #expect(info.command.shouldDisplay)
        #expect(flag.shouldDisplay)
        #expect(!flag.isOptional)
        #expect(!flag.isRepeating)
        #expect(flag.valueName == nil)
        #expect(flag.parsingStrategy == "default")
    }

    @Test func decodesExtensions() throws {
        let ext = try CommandExtensions.decode(from: fixture("tar-ext.json"))
        #expect(ext.arguments.contains(CommandExtensions.argument(path: "--create.archive", type: "file")))
    }
}

extension CommandExtensions {
    fileprivate static func argument(path: String, type: String) -> ArgumentExtension {
        try! JSONDecoder().decode(
            ArgumentExtension.self,
            from: Data(#"{"path": "\#(path)", "type": "\#(type)"}"#.utf8)
        )
    }
}
