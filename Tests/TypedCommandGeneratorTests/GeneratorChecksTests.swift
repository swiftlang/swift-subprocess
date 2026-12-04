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

private func optionJSON(_ name: String) -> String {
    #"{"kind": "option", "names": [{"kind": "long", "name": "\#(name)"}]}"#
}

private func positionalJSON(_ name: String, strategy: String? = nil) -> String {
    let extra = strategy.map { ", \"parsingStrategy\": \"\($0)\"" } ?? ""
    return #"{"kind": "positional", "valueName": "\#(name)"\#(extra)}"#
}

private func commandJSON(
    _ name: String,
    arguments: [String] = [],
    subcommands: [String] = [],
    hidden: Bool = false
) -> String {
    #"{"commandName": "\#(name)", "shouldDisplay": \#(!hidden), "arguments": [\#(arguments.joined(separator: ","))], "subcommands": [\#(subcommands.joined(separator: ","))]}"#
}

private func definition(_ command: String, extensions: String = "{}") throws -> ToolDefinition {
    ToolDefinition(
        info: try ToolInfo.decode(from: Data(#"{"serializationVersion": 0, "command": \#(command)}"#.utf8)),
        extensions: try CommandExtensions.decode(from: Data(extensions.utf8))
    )
}

private func generationError(_ tools: [ToolDefinition], options: GeneratorOptions = GeneratorOptions()) -> GeneratorError? {
    do {
        _ = try generateTypedCommands(for: tools, options: options)
        return nil
    } catch let error as GeneratorError {
        return error
    } catch {
        return nil
    }
}

@Suite("Generator checks")
struct GeneratorChecksTests {
    // MARK: Names that normalize to nothing

    @Test func anArgumentThatNormalizesToNothingIsAnError() throws {
        let tool = try definition(commandJSON("tool", arguments: [positionalJSON("--")]))

        #expect(generationError([tool]) == .unusableName(command: "tool", spelling: "--"))
    }

    @Test func aSubcommandThatNormalizesToNothingIsAnError() throws {
        let tool = try definition(commandJSON("tool", subcommands: [commandJSON("-")]))

        #expect(generationError([tool]) == .unusableName(command: "tool", spelling: "-"))
    }

    @Test func aToolThatNormalizesToNothingIsAnError() throws {
        let tool = try definition(commandJSON("!!!"))

        #expect(generationError([tool]) == .unusableName(command: "!!!", spelling: "!!!"))
    }

    @Test func aNameOverrideRescuesAnArgumentThatNormalizesToNothing() throws {
        let tool = try definition(
            commandJSON("tool", arguments: [positionalJSON("--")]),
            extensions: #"{"arguments": [{"path": "--", "name": "files"}]}"#
        )

        let source = try generateTypedCommands(for: [tool])

        #expect(source.contains("var files: String"))
    }

    // MARK: Tools that collide

    @Test func twoToolsWithTheSameTypeNameAreAnError() throws {
        let first = try definition(commandJSON("foo-bar"))
        let second = try definition(commandJSON("foo_bar"))

        #expect(
            generationError([first, second])
                == .toolCollision(name: "FooBarCommand", first: "foo-bar", second: "foo_bar")
        )
    }

    @Test func twoToolsWithTheSameFunctionNameAreAnError() throws {
        let first = try definition(commandJSON("AB"))
        let second = try definition(commandJSON("ab"))

        #expect(generationError([first, second]) == .toolCollision(name: "ab", first: "AB", second: "ab"))
    }

    @Test func theSameToolTwiceIsAnError() throws {
        let tool = try definition(commandJSON("tool"))

        #expect(generationError([tool, tool]) == .toolCollision(name: "ToolCommand", first: "tool", second: "tool"))
    }

    // MARK: Extension entries that match nothing

    @Test func anArgumentsEntryThatMatchesNothingIsAnError() throws {
        let tool = try definition(
            commandJSON("tool", arguments: [positionalJSON("output")]),
            extensions: #"{"arguments": [{"path": "outptu", "type": "file"}]}"#
        )

        #expect(generationError([tool]) == .unknownExtensionPath(tool: "tool", kind: "arguments", path: "outptu"))
    }

    @Test func aRunnableEntryThatMatchesNothingIsAnError() throws {
        let tool = try definition(
            commandJSON("tool", subcommands: [commandJSON("create")]),
            extensions: #"{"runnable": ["creat"]}"#
        )

        #expect(generationError([tool]) == .unknownExtensionPath(tool: "tool", kind: "runnable", path: "creat"))
    }

    @Test func anOutputEntryThatMatchesNothingIsAnError() throws {
        let tool = try definition(commandJSON("tool"), extensions: #"{"output": ["sub"]}"#)

        #expect(generationError([tool]) == .unknownExtensionPath(tool: "tool", kind: "output", path: "sub"))
    }

    @Test func entriesMayNameTheToolItselfAndHiddenCommands() throws {
        let tool = try definition(
            commandJSON("tool", subcommands: [commandJSON("secret", hidden: true)]),
            extensions: #"{"runnable": [".", "secret"], "output": ["."]}"#
        )

        let source = try generateTypedCommands(for: [tool])

        #expect(source.contains("struct ToolCommand: OutputCommand, Sendable"))
        #expect(!source.contains("SecretCommand"))
    }

    // MARK: Parsing strategies

    @Test func aNonDefaultParsingStrategyIsAnError() throws {
        let tool = try definition(commandJSON("tool", arguments: [positionalJSON("rest", strategy: "postTerminator")]))

        #expect(
            generationError([tool])
                == .unsupportedParsingStrategy(command: "tool", argument: "rest", strategy: "postTerminator")
        )
    }

    @Test func theDefaultParsingStrategyIsAccepted() throws {
        let tool = try definition(commandJSON("tool", arguments: [positionalJSON("rest", strategy: "default")]))

        #expect(generationError([tool]) == nil)
    }

    // MARK: Hidden selections

    @Test func selectingAHiddenCommandNeedsIncludeHidden() throws {
        let tool = try definition(commandJSON("tool", subcommands: [commandJSON("secret", hidden: true)]))
        let selection = ["tool": ["secret"]]

        #expect(
            generationError([tool], options: GeneratorOptions(commands: selection))
                == .hiddenSelection(tool: "tool", path: "secret")
        )

        let source = try generateTypedCommands(
            for: [tool],
            options: GeneratorOptions(includeHidden: true, commands: selection)
        )
        #expect(source.contains("struct SecretCommand"))
    }

    @Test func aCommandBelowAHiddenParentIsHiddenToo() throws {
        let tool = try definition(
            commandJSON("tool", subcommands: [commandJSON("a", subcommands: [commandJSON("b")], hidden: true)])
        )

        #expect(
            generationError([tool], options: GeneratorOptions(commands: ["tool": ["a.b"]]))
                == .hiddenSelection(tool: "tool", path: "a.b")
        )
    }

    // MARK: Literals

    @Test func controlCharactersInNamesAreEscapedInTheGeneratedSource() throws {
        let tool = try definition(
            commandJSON(
                "tool",
                subcommands: [
                    commandJSON(#"tab\there"#),
                    commandJSON(#"cr\rhere"#),
                    commandJSON(#"nul\u0000here"#),
                ]
            )
        )

        let source = try generateTypedCommands(for: [tool])

        #expect(source.contains(#""tab\there""#))
        #expect(source.contains(#""cr\rhere""#))
        #expect(source.contains(#""nul\0here""#))
    }

    // MARK: Messages

    @Test func theNewErrorsSayWhatIsWrong() {
        let cases: [(GeneratorError, [String])] = [
            (.unusableName(command: "tool", spelling: "--"), ["'tool'", "'--'", "no letters or digits"]),
            (.toolCollision(name: "FooCommand", first: "foo", second: "Foo"), ["'foo'", "'Foo'", "'FooCommand'"]),
            (.unknownExtensionPath(tool: "tool", kind: "runnable", path: "creat"), ["runnable", "'creat'", "'tool'"]),
            (
                .unsupportedParsingStrategy(command: "tool", argument: "rest", strategy: "postTerminator"),
                ["'rest'", "'postTerminator'", "'tool'"]
            ),
            (.hiddenSelection(tool: "tool", path: "secret"), ["'secret'", "'tool'", "includeHidden"]),
        ]
        for (error, fragments) in cases {
            let text = String(describing: error)
            for fragment in fragments {
                #expect(text.contains(fragment), "\(text)")
            }
        }
    }
}
