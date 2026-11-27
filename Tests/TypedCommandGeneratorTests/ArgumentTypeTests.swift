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
       "arguments": [
         {"kind": "option", "valueName": "jobs", "names": [{"kind": "short", "name": "j"}]},
         {"kind": "option", "valueName": "ratio", "names": [{"kind": "long", "name": "ratio"}]},
         {"kind": "option", "valueName": "strict", "names": [{"kind": "long", "name": "strict"}]},
         {"kind": "option", "valueName": "output", "names": [{"kind": "long", "name": "output"}]},
         {"kind": "option", "valueName": "include_dir", "names": [{"kind": "short", "name": "I"}]},
         {"kind": "positional", "valueName": "count", "isOptional": true}
       ]
     }}
    """#

private let typedExtensions = #"""
    {"arguments": [
      {"path": "jobs", "type": "int"},
      {"path": "ratio", "type": "double"},
      {"path": "strict", "type": "bool"},
      {"path": "output", "style": "equals"},
      {"path": "include_dir", "type": "file", "style": "joined"},
      {"path": "count", "type": "int"}
    ]}
    """#

private func generate(extensions: String) throws -> String {
    let tool = ToolDefinition(
        info: try ToolInfo.decode(from: Data(demoJSON.utf8)),
        extensions: try CommandExtensions.decode(from: Data(extensions.utf8))
    )
    return try generateTypedCommands(for: [tool])
}

@Suite("Argument types and option spellings")
struct ArgumentTypeTests {
    @Test func valueTypesChangeThePayloadType() throws {
        let source = try generate(extensions: typedExtensions)
        #expect(source.contains("case jobs(Int)"))
        #expect(source.contains("case ratio(Double)"))
        #expect(source.contains("case strict(Bool)"))
        #expect(source.contains("case includeDir(FilePath)"))
        #expect(source.contains("public var count: Int?"))
    }

    @Test func optionStylesChangeTheSpelling() throws {
        let source = try generate(extensions: typedExtensions)
        #expect(source.contains(#"return ["--output=" + String(describing: value)]"#))
        #expect(source.contains(#"return ["-I" + String(describing: value)]"#))
        #expect(source.contains(#"return ["-j", String(describing: value)]"#))
    }

    @Test func withoutAdjustmentsEverythingIsAStringWithSeparateValues() throws {
        let source = try generate(extensions: "{}")
        #expect(source.contains("case jobs(String)"))
        #expect(source.contains(#"return ["-j", String(describing: value)]"#))
    }

    @Test func anUnknownTypeIsAnError() {
        #expect(throws: GeneratorError.unknownArgumentType(command: "demo", path: "jobs", type: "float")) {
            try generate(extensions: #"{"arguments": [{"path": "jobs", "type": "float"}]}"#)
        }
    }

    @Test func anUnknownStyleIsAnError() {
        #expect(throws: GeneratorError.unknownOptionStyle(command: "demo", path: "output", style: "glued")) {
            try generate(extensions: #"{"arguments": [{"path": "output", "style": "glued"}]}"#)
        }
    }

    @Test func aStyleOnAPositionalIsAnError() {
        #expect(throws: GeneratorError.styleRequiresAnOption(command: "demo", path: "count")) {
            try generate(extensions: #"{"arguments": [{"path": "count", "style": "equals"}]}"#)
        }
    }

    @Test func anEntryCanSetOnlyAStyle() throws {
        let extensions = try CommandExtensions.decode(
            from: Data(#"{"arguments": [{"path": "a", "style": "equals"}]}"#.utf8)
        )
        #expect(extensions.arguments.count == 1)
        #expect(extensions.arguments[0].type == nil)
        #expect(extensions.arguments[0].style == "equals")
    }
}
