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

private func flagJSON(_ name: String) -> String {
    #"{"kind": "flag", "names": [{"kind": "long", "name": "\#(name)"}]}"#
}

private func positionalJSON(_ name: String, optional: Bool = false) -> String {
    #"{"kind": "positional", "valueName": "\#(name)", "isOptional": \#(optional)}"#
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

private func generationError(_ tool: ToolDefinition, options: GeneratorOptions = GeneratorOptions()) -> GeneratorError? {
    do {
        _ = try generateTypedCommands(for: [tool], options: options)
        return nil
    } catch let error as GeneratorError {
        return error
    } catch {
        return nil
    }
}

private func namespaceError(_ namespace: String, declare: Bool) -> GeneratorError? {
    do {
        _ = try generateTypedCommands(
            for: [],
            options: GeneratorOptions(namespace: namespace, declareNamespace: declare)
        )
        return nil
    } catch let error as GeneratorError {
        return error
    } catch {
        return nil
    }
}

@Suite("Name collisions")
struct NameCollisionTests {
    @Test func twoOptionsThatNormalizeToOneNameAreRejected() throws {
        let tool = try definition(commandJSON("tool", arguments: [optionJSON("input-file"), optionJSON("input_file")]))

        #expect(
            generationError(tool)
                == .nameCollision(
                    command: "tool",
                    name: "inputFile",
                    first: "option '--input-file'",
                    second: "option '--input_file'"
                )
        )
    }

    @Test func theErrorNamesTheCommandTheNameAndBothSpellings() throws {
        let tool = try definition(commandJSON("tool", arguments: [optionJSON("input-file"), optionJSON("input_file")]))

        let text = generationError(tool).map { String(describing: $0) } ?? ""
        #expect(text.contains("'tool'"))
        #expect(text.contains("'inputFile'"))
        #expect(text.contains("option '--input-file'"))
        #expect(text.contains("option '--input_file'"))
    }

    @Test func aPositionalNamedLikeTheParentPropertyIsRejected() throws {
        let tool = try definition(
            commandJSON("tool", subcommands: [commandJSON("sub", arguments: [positionalJSON("parent")])])
        )

        #expect(
            generationError(tool)
                == .nameCollision(
                    command: "tool sub",
                    name: "parent",
                    first: "generated property 'parent'",
                    second: "positional '<parent>'"
                )
        )
    }

    @Test func theExecutablePropertyIsReservedOnTheToolOnly() throws {
        let root = try definition(commandJSON("tool", arguments: [positionalJSON("executable")]))
        #expect(
            generationError(root)
                == .nameCollision(
                    command: "tool",
                    name: "executable",
                    first: "generated property 'executable'",
                    second: "positional '<executable>'"
                )
        )

        let sub = try definition(
            commandJSON("tool", subcommands: [commandJSON("sub", arguments: [positionalJSON("executable")])])
        )
        #expect(generationError(sub) == nil)
    }

    @Test func theGeneratedMethodNamesAreReserved() throws {
        let methods = [
            ("configuration", "generated method 'configuration()'"),
            ("commandArguments", "generated method 'commandArguments()'"),
            ("summaryComponents", "generated method 'summaryComponents()'"),
            ("invocationSummary", "generated property 'invocationSummary'"),
        ]
        for (name, first) in methods {
            let tool = try definition(commandJSON("tool", arguments: [positionalJSON(name)]))
            #expect(
                generationError(tool)
                    == .nameCollision(command: "tool", name: name, first: first, second: "positional '<\(name)>'")
            )
        }
    }

    @Test func theOptionsPropertyIsReservedOnlyWhenTheCommandHasOptions() throws {
        let withOptions = try definition(commandJSON("tool", arguments: [flagJSON("verbose"), positionalJSON("options")]))
        #expect(
            generationError(withOptions)
                == .nameCollision(
                    command: "tool",
                    name: "options",
                    first: "generated property 'options'",
                    second: "positional '<options>'"
                )
        )

        let without = try definition(commandJSON("tool", arguments: [positionalJSON("options")]))
        #expect(generationError(without) == nil)
    }

    @Test func anOptionNamedLikeTheOptionTypesMethodIsRejected() throws {
        let tool = try definition(commandJSON("tool", arguments: [optionJSON("arguments")]))

        #expect(
            generationError(tool)
                == .nameCollision(
                    command: "tool",
                    name: "arguments",
                    first: "generated method 'arguments()'",
                    second: "option '--arguments'"
                )
        )
    }

    @Test func anOptionNamedLikeTheOptionTypesSpellingMethodIsRejected() throws {
        let tool = try definition(commandJSON("tool", arguments: [optionJSON("spelling")]))

        #expect(
            generationError(tool)
                == .nameCollision(
                    command: "tool",
                    name: "spelling",
                    first: "generated method 'spelling()'",
                    second: "option '--spelling'"
                )
        )
    }

    @Test func anOptionalPositionalNamedArgumentsDoesNotShadowTheGeneratedLocal() throws {
        let tool = try definition(commandJSON("tool", arguments: [positionalJSON("arguments", optional: true)]))

        let source = try generateTypedCommands(for: [tool])

        #expect(source.contains("if let value = self.arguments"))
    }

    @Test func aSubcommandAndAPositionalWithTheSameNameAreRejected() throws {
        let tool = try definition(
            commandJSON("tool", arguments: [positionalJSON("create")], subcommands: [commandJSON("create")])
        )

        #expect(
            generationError(tool)
                == .nameCollision(
                    command: "tool",
                    name: "create",
                    first: "positional '<create>'",
                    second: "subcommand 'create'"
                )
        )
    }

    @Test func subcommandsThatNormalizeToOneNameAreRejected() throws {
        let tool = try definition(
            commandJSON("tool", subcommands: [commandJSON("diff-index"), commandJSON("diff_index")])
        )

        #expect(
            generationError(tool)
                == .nameCollision(
                    command: "tool",
                    name: "diffIndex",
                    first: "subcommand 'diff-index'",
                    second: "subcommand 'diff_index'"
                )
        )
    }

    @Test func subcommandsThatShareOnlyATypeNameAreRejected() throws {
        let tool = try definition(commandJSON("tool", subcommands: [commandJSON("a-b"), commandJSON("AB")]))

        #expect(
            generationError(tool)
                == .nameCollision(
                    command: "tool",
                    name: "ABCommand",
                    first: "subcommand 'a-b'",
                    second: "subcommand 'AB'"
                )
        )
    }

    @Test func theSameNameInDifferentScopesIsNotACollision() throws {
        let tool = try definition(
            commandJSON(
                "tool",
                arguments: [flagJSON("verbose")],
                subcommands: [commandJSON("sub", arguments: [optionJSON("parent"), flagJSON("verbose")])]
            )
        )

        let source = try generateTypedCommands(for: [tool])

        #expect(source.contains("case parent(String)"))
        #expect(source.components(separatedBy: "case verbose").count == 3)
    }

    @Test func anExtensionNameReplacesTheDerivedOne() throws {
        let tool = try definition(
            commandJSON("tool", arguments: [positionalJSON("executable")]),
            extensions: #"{"arguments": [{"path": "executable", "name": "program"}]}"#
        )

        let source = try generateTypedCommands(for: [tool])

        #expect(source.contains("var program: String"))
        #expect(!source.contains("var executable: String"))
    }

    @Test func anExtensionNameResolvesACollision() throws {
        let tool = try definition(
            commandJSON("tool", arguments: [optionJSON("input-file"), optionJSON("input_file")]),
            extensions: #"{"arguments": [{"path": "input_file", "name": "legacyInputFile"}]}"#
        )

        let source = try generateTypedCommands(for: [tool])

        #expect(source.contains("case inputFile(String)"))
        #expect(source.contains("case legacyInputFile(String)"))
    }

    @Test(arguments: ["", "My Tools", "1Tools", "Tools.", ".Tools", "System..Commands", "class"])
    func anInvalidNamespaceIsRejected(namespace: String) {
        let text = namespaceError(namespace, declare: false).map { String(describing: $0) } ?? ""
        #expect(text.contains("is not usable"))
    }

    @Test(arguments: ["Tools", "_Tools", "Tools2"])
    func aSimpleIdentifierIsAcceptedAsANamespace(namespace: String) {
        #expect(namespaceError(namespace, declare: true) == nil)
    }

    @Test func aNestedNamespaceNeedsToExistAlready() throws {
        #expect(namespaceError("System.Commands", declare: false) == nil)
        let text = namespaceError("System.Commands", declare: true).map { String(describing: $0) } ?? ""
        #expect(text.contains("nested namespace"))

        let tool = try definition(commandJSON("tool"))
        let source = try generateTypedCommands(
            for: [tool],
            options: GeneratorOptions(namespace: "System.Commands", declareNamespace: false)
        )
        #expect(source.contains("extension System.Commands {"))
    }
}
