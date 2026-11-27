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

private let toolJSON = #"""
    {"serializationVersion": 0,
     "command": {
       "commandName": "tool",
       "arguments": [{"kind": "flag", "valueName": "verbose", "names": [{"kind": "long", "name": "verbose"}]}],
       "subcommands": [{"commandName": "sub"}]
     }}
    """#

@Suite("Generated access levels")
struct GeneratedAccessTests {
    private func source(access: AccessLevel = .public) throws -> String {
        let tool = ToolDefinition(info: try ToolInfo.decode(from: Data(toolJSON.utf8)))
        return try generateTypedCommands(for: [tool], options: GeneratorOptions(access: access))
    }

    @Test func theMechanismBehindConfigurationIsNotPublic() throws {
        let source = try source()

        #expect(source.contains("public func configuration() -> Configuration"))
        #expect(source.contains("func commandArguments() -> [String]"))
        #expect(!source.contains("public func commandArguments"))
        #expect(source.contains("func arguments() -> [String]"))
        #expect(!source.contains("public func arguments"))
    }

    @Test func theFactoriesAreTheOnlyWayToBuildACommand() throws {
        let source = try source()

        #expect(source.contains("public static func tool("))
        #expect(source.contains("public func sub("))
        #expect(source.contains("init("))
        #expect(!source.contains("public init("))
    }

    @Test func theParentIsAConstant() throws {
        let source = try source()

        #expect(source.contains("public let parent: "))
        #expect(!source.contains("public var parent"))
    }

    @Test func anInternalLevelDeclaresNothingPublic() throws {
        let source = try source(access: .internal)

        #expect(!source.contains("public "))
        #expect(source.contains("internal let parent: "))
    }
}
