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

private func commandJSON(
    _ name: String,
    subcommands: [String] = [],
    defaultSubcommand: String? = nil
) -> String {
    let defaultKey = defaultSubcommand.map { ", \"defaultSubcommand\": \"\($0)\"" } ?? ""
    return #"{"commandName": "\#(name)"\#(defaultKey), "subcommands": [\#(subcommands.joined(separator: ","))]}"#
}

private func source(_ command: String, extensions: String = "{}") throws -> String {
    let tool = ToolDefinition(
        info: try ToolInfo.decode(from: Data(#"{"serializationVersion": 0, "command": \#(command)}"#.utf8)),
        extensions: try CommandExtensions.decode(from: Data(extensions.utf8))
    )
    return try generateTypedCommands(for: [tool])
}

@Suite("Which commands are runnable")
struct DefaultConformanceTests {
    @Test func aLeafIsRunnableWithNoExtensionFile() throws {
        let generated = try source(commandJSON("tool"))

        #expect(generated.contains("struct ToolCommand: OutputCommand, Sendable"))
    }

    @Test func aParentIsNotRunnableByDefaultButItsLeavesAre() throws {
        let generated = try source(commandJSON("tool", subcommands: [commandJSON("sub")]))

        #expect(generated.contains("struct ToolCommand: Sendable"))
        #expect(generated.contains("struct SubCommand: OutputCommand, Sendable"))
    }

    @Test func aParentWithADefaultSubcommandIsRunnable() throws {
        let generated = try source(
            commandJSON("tool", subcommands: [commandJSON("sub")], defaultSubcommand: "sub")
        )

        #expect(generated.contains("struct ToolCommand: OutputCommand, Sendable"))
    }

    @Test func aParentListedInRunnableGetsCommand() throws {
        let generated = try source(
            commandJSON("tool", subcommands: [commandJSON("sub")]),
            extensions: #"{"runnable": ["."]}"#
        )

        #expect(generated.contains("struct ToolCommand: Command, Sendable"))
        #expect(!generated.contains("struct ToolCommand: OutputCommand"))
    }

    @Test func aParentListedInOutputGetsOutputCommand() throws {
        let generated = try source(
            commandJSON("tool", subcommands: [commandJSON("sub")]),
            extensions: #"{"output": ["."]}"#
        )

        #expect(generated.contains("struct ToolCommand: OutputCommand, Sendable"))
    }

    @Test func outputWinsWhenBothListsNameACommand() throws {
        let generated = try source(
            commandJSON("tool", subcommands: [commandJSON("sub")]),
            extensions: #"{"runnable": ["."], "output": ["."]}"#
        )

        #expect(generated.contains("struct ToolCommand: OutputCommand, Sendable"))
    }

    @Test func aLeafListedInRunnableIsStillOutputCommand() throws {
        let generated = try source(commandJSON("tool"), extensions: #"{"runnable": ["."]}"#)

        #expect(generated.contains("struct ToolCommand: OutputCommand, Sendable"))
    }

    @Test func onlyTheLeavesOfADeepTreeAreRunnable() throws {
        let tree = commandJSON("tool", subcommands: [commandJSON("a", subcommands: [commandJSON("b")])])

        let generated = try source(tree)

        #expect(generated.contains("struct ToolCommand: Sendable"))
        #expect(generated.contains("struct ACommand: Sendable"))
        #expect(generated.contains("struct BCommand: OutputCommand, Sendable"))
    }
}
