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

private let demoJSON = #"""
    {"serializationVersion": 0,
     "command": {
       "commandName": "demo",
       "abstract": "A demo tool.",
       "arguments": [
         {"kind": "flag", "valueName": "verbose", "names": [{"kind": "long", "name": "verbose"}]},
         {"kind": "option", "valueName": "output_file", "names": [{"kind": "short", "name": "o"}]},
         {"kind": "positional", "valueName": "input", "isRepeating": true}
       ],
       "subcommands": [{"commandName": "init", "superCommands": ["demo"]}]
     }}
    """#

private func demo(extensions: CommandExtensions = CommandExtensions()) throws -> ToolDefinition {
    ToolDefinition(info: try ToolInfo.decode(from: Data(demoJSON.utf8)), extensions: extensions)
}

@Suite("Emitter")
struct EmitterTests {
    @Test func declaresTheNamespaceByDefault() throws {
        let source = try generateTypedCommands(for: [demo()])
        #expect(source.contains("public enum Commands {}"))
        #expect(source.contains("extension Commands {"))
    }

    @Test func canSkipTheNamespaceDeclaration() throws {
        let source = try generateTypedCommands(for: [demo()], options: GeneratorOptions(declareNamespace: false))
        #expect(!source.contains("enum Commands"))
    }

    @Test func namespaceIsConfigurable() throws {
        let source = try generateTypedCommands(for: [demo()], options: GeneratorOptions(namespace: "Tools"))
        #expect(source.contains("public enum Tools {}"))
        #expect(source.contains("extension Tools {"))
    }

    @Test func honorsTheAccessLevel() throws {
        let source = try generateTypedCommands(for: [demo()], options: GeneratorOptions(access: .package))
        #expect(source.contains("package struct DemoCommand"))
        #expect(source.contains("package import Subprocess"))
        #expect(!source.contains("public "))
    }

    @Test func escapesKeywordsAndCamelCasesNames() throws {
        let source = try generateTypedCommands(for: [demo()])
        #expect(source.contains("func `init`("))
        #expect(source.contains("struct InitCommand"))
        #expect(source.contains("case outputFile(String)"))
    }

    @Test func spellsOptionsAndFlags() throws {
        let source = try generateTypedCommands(for: [demo()])
        #expect(source.contains(#"return ["--verbose"]"#))
        #expect(source.contains(#"return ["-o", String(describing: value)]"#))
    }

    @Test func emitsConformancesFromExtensions() throws {
        let extensions = CommandExtensions(runnable: ["."], output: ["init"])
        let source = try generateTypedCommands(for: [demo(extensions: extensions)])
        #expect(source.contains("struct DemoCommand: Command, Sendable"))
        #expect(source.contains("struct InitCommand: OutputCommand, Sendable"))
    }

    @Test func importsFilePathOnlyWhenNeeded() throws {
        let plain = try generateTypedCommands(for: [demo()])
        #expect(!plain.contains("FilePath"))

        let extensions = CommandExtensions(arguments: [try decodeArgumentExtension(path: "input", type: "file")])
        let withFile = try generateTypedCommands(for: [demo(extensions: extensions)])
        #expect(withFile.contains("[FilePath]"))
        #expect(withFile.contains("import System"))
    }

    @Test func outputIsDeterministic() throws {
        let first = try generateTypedCommands(for: [demo()])
        let second = try generateTypedCommands(for: [demo()])
        #expect(first == second)
    }

    @Test func reportsArgumentsWithNoName() throws {
        let data = Data(
            #"{"serializationVersion": 0, "command": {"commandName": "demo", "arguments": [{"kind": "positional"}]}}"#.utf8
        )
        let tool = ToolDefinition(info: try ToolInfo.decode(from: data))
        #expect(throws: GeneratorError.argumentHasNoName(command: "demo")) {
            try generateTypedCommands(for: [tool])
        }
    }
}

private func decodeArgumentExtension(path: String, type: String) throws -> ArgumentExtension {
    try JSONDecoder().decode(
        ArgumentExtension.self,
        from: Data(#"{"path": "\#(path)", "type": "\#(type)"}"#.utf8)
    )
}
