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

private let hiddenJSON = #"""
    {"serializationVersion": 0,
     "command": {
       "commandName": "demo",
       "arguments": [
         {"kind": "flag", "valueName": "visible", "names": [{"kind": "long", "name": "visible"}]},
         {"kind": "flag", "valueName": "secret", "shouldDisplay": false,
          "names": [{"kind": "long", "name": "secret"}]}
       ],
       "subcommands": [{"commandName": "hidden", "shouldDisplay": false, "superCommands": ["demo"]}]
     }}
    """#

private func hiddenDemo() throws -> ToolDefinition {
    ToolDefinition(info: try ToolInfo.decode(from: Data(hiddenJSON.utf8)))
}

@Suite("Hidden arguments and commands")
struct HiddenTests {
    @Test func hiddenItemsAreSkippedByDefault() throws {
        let source = try generateTypedCommands(for: [hiddenDemo()])
        #expect(source.contains("case visible"))
        #expect(!source.contains("secret"))
        #expect(!source.contains("HiddenCommand"))
    }

    @Test func hiddenItemsCanBeIncluded() throws {
        let source = try generateTypedCommands(
            for: [hiddenDemo()],
            options: GeneratorOptions(includeHidden: true)
        )
        #expect(source.contains("case visible"))
        #expect(source.contains("case secret"))
        #expect(source.contains("struct HiddenCommand"))
    }

    @Test func theCommandLineEnablesHiddenItems() throws {
        let enabled = try GeneratorInvocation.parse(["--output-file", "o", "--include-hidden", "a.json"])
        #expect(enabled.options.includeHidden)

        let defaults = try GeneratorInvocation.parse(["--output-file", "o", "a.json"])
        #expect(!defaults.options.includeHidden)
    }

    @Test func theConfigurationCanEnableHiddenItems() throws {
        let configuration = try GeneratorConfiguration.decode(from: Data(#"{"includeHidden": true}"#.utf8))
        #expect(configuration.includeHidden == true)
    }
}
