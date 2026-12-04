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

private func argumentJSON(
    kind: String,
    names: [(kind: String, name: String)],
    valueName: String? = nil
) -> String {
    let spelled = names.map { #"{"kind": "\#($0.kind)", "name": "\#($0.name)"}"# }.joined(separator: ",")
    let value = valueName.map { #""valueName": "\#($0)", "# } ?? ""
    return #"{"kind": "\#(kind)", \#(value)"names": [\#(spelled)]}"#
}

private func positionalJSON(_ name: String) -> String {
    #"{"kind": "positional", "valueName": "\#(name)"}"#
}

private func commandJSON(_ name: String, arguments: [String] = [], subcommands: [String] = []) -> String {
    #"{"commandName": "\#(name)", "arguments": [\#(arguments.joined(separator: ","))], "subcommands": [\#(subcommands.joined(separator: ","))]}"#
}

private func definition(_ command: String, extensions: String = "{}") throws -> ToolDefinition {
    ToolDefinition(
        info: try ToolInfo.decode(from: Data(#"{"serializationVersion": 0, "command": \#(command)}"#.utf8)),
        extensions: try CommandExtensions.decode(from: Data(extensions.utf8))
    )
}

private func generationError(_ tool: ToolDefinition) -> GeneratorError? {
    do {
        _ = try generateTypedCommands(for: [tool])
        return nil
    } catch let error as GeneratorError {
        return error
    } catch {
        return nil
    }
}

@Suite("Further long names and argument paths")
struct AliasAndPathTests {
    // MARK: Further long names

    @Test func aFlagWithTwoLongNamesGetsACaseForEach() throws {
        let flag = argumentJSON(
            kind: "flag",
            names: [("long", "enable-netrc"), ("long", "disable-netrc"), ("short", "n")]
        )
        let tool = try definition(commandJSON("tool", arguments: [flag]))

        let source = try generateTypedCommands(for: [tool])

        #expect(source.contains("case enableNetrc"))
        #expect(source.contains("case disableNetrc"))
        #expect(source.contains(#"return ["--enable-netrc"]"#))
        #expect(source.contains(#"return ["--disable-netrc"]"#))
        #expect(!source.contains(#"["-n"]"#))
    }

    @Test func theExistingCaseKeepsItsNameAndSpelling() throws {
        let flag = argumentJSON(
            kind: "flag",
            names: [("long", "enable-netrc"), ("long", "disable-netrc")],
            valueName: "netrc"
        )
        let tool = try definition(commandJSON("tool", arguments: [flag]))

        let source = try generateTypedCommands(for: [tool])

        #expect(source.contains("case netrc"))
        #expect(source.contains(#"return ["--enable-netrc"]"#))
        #expect(source.contains("case disableNetrc"))
    }

    @Test func anOptionsFurtherNamesCarryItsValueAndStyle() throws {
        let option = argumentJSON(kind: "option", names: [("long", "output"), ("long", "out")])
        let tool = try definition(
            commandJSON("tool", arguments: [option]),
            extensions: #"{"arguments": [{"path": "--output", "style": "equals"}]}"#
        )

        let source = try generateTypedCommands(for: [tool])

        #expect(source.contains("case output(String)"))
        #expect(source.contains("case out(String)"))
        #expect(source.contains(#""--output=""#))
        #expect(source.contains(#""--out=""#))
    }

    @Test func aNameThatRepeatsAnEarlierOneIsDropped() throws {
        let flag = argumentJSON(
            kind: "flag",
            names: [("long", "help"), ("short", "h"), ("longWithSingleDash", "help")]
        )
        let tool = try definition(commandJSON("tool", arguments: [flag]))

        let source = try generateTypedCommands(for: [tool])

        #expect(source.contains(#"return ["--help"]"#))
        #expect(!source.contains(#""-help""#))
    }

    @Test func aFurtherNameThatCollidesWithAnotherArgumentIsReported() throws {
        let first = argumentJSON(kind: "flag", names: [("long", "alpha"), ("long", "beta")])
        let second = argumentJSON(kind: "flag", names: [("long", "beta")])
        let tool = try definition(commandJSON("tool", arguments: [first, second]))

        #expect(
            generationError(tool)
                == .nameCollision(command: "tool", name: "beta", first: "flag '--beta'", second: "flag '--beta'")
        )
    }

    @Test func aFurtherNameCanBeRenamedThroughItsOwnSpelling() throws {
        let flag = argumentJSON(kind: "flag", names: [("long", "enable-x"), ("long", "disable-x")])
        let tool = try definition(
            commandJSON("tool", arguments: [flag]),
            extensions: #"{"arguments": [{"path": "--disable-x", "name": "turnOff"}]}"#
        )

        let source = try generateTypedCommands(for: [tool])

        #expect(source.contains("case turnOff"))
        #expect(source.contains(#"return ["--disable-x"]"#))
    }

    // MARK: Spellings as extension paths

    @Test func twoArgumentsThatShareAValueNameCanBeAddressedBySpelling() throws {
        let input = argumentJSON(kind: "option", names: [("long", "input")], valueName: "path")
        let output = argumentJSON(kind: "option", names: [("long", "output")], valueName: "path")
        let plain = try definition(commandJSON("tool", arguments: [input, output]))

        let message = generationError(plain).map { String(describing: $0) } ?? ""
        #expect(message.contains(#""path": "--output""#))

        let fixed = try definition(
            commandJSON("tool", arguments: [input, output]),
            extensions: #"{"arguments": [{"path": "--input", "name": "inputPath"}, {"path": "--output", "name": "outputPath"}]}"#
        )
        let source = try generateTypedCommands(for: [fixed])

        #expect(source.contains("case inputPath(String)"))
        #expect(source.contains("case outputPath(String)"))
    }

    @Test func aSpellingEntryWinsOverAValueNameEntry() throws {
        let option = argumentJSON(kind: "option", names: [("long", "count")], valueName: "value")
        let tool = try definition(
            commandJSON("tool", arguments: [option]),
            extensions: #"{"arguments": [{"path": "value", "type": "string"}, {"path": "--count", "type": "int"}]}"#
        )

        let source = try generateTypedCommands(for: [tool])

        #expect(source.contains("case value(Int)"))
    }

    // MARK: Messages

    @Test func theCollisionMessageSuggestsThePathToUse() throws {
        let tool = try definition(
            commandJSON("tool", subcommands: [commandJSON("sub", arguments: [positionalJSON("parent")])])
        )

        let message = generationError(tool).map { String(describing: $0) } ?? ""

        #expect(message.contains(#"{"path": "sub.parent", "name": "another"}"#))
    }

    @Test func aCollisionWithASubcommandSuggestsNoArgumentPath() throws {
        let tool = try definition(
            commandJSON("tool", arguments: [positionalJSON("create")], subcommands: [commandJSON("create")])
        )

        let message = generationError(tool).map { String(describing: $0) } ?? ""

        #expect(message.contains("twice"))
        #expect(!message.contains(#""path":"#))
    }
}
