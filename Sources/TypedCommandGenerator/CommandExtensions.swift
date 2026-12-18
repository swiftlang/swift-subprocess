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

package import Foundation

/// Extra information the ToolInfo schema can't express, read from a sibling
/// `<tool>-ext.json` file.
package struct CommandExtensions: Decodable, Sendable, Hashable {
    /// Argument type overrides.
    package var arguments: [ArgumentExtension]
    /// Command paths whose types conform to `Command`. The tool itself is
    /// `"."`; subcommands are dotted raw command names such as `"--create"`.
    package var runnable: [String]
    /// Command paths whose types conform to `OutputCommand`.
    package var output: [String]
    /// The dotted command paths of this tool to generate. When present it overrides the
    /// configuration's selection for the tool; `nil` leaves the configuration in effect.
    package var commands: [String]?
    /// Subcommands of a driver that are described by files of their own, keyed by the
    /// name each has under the driver.
    package var subcommands: [String: SubcommandSource]

    private enum CodingKeys: String, CodingKey {
        case arguments, runnable, output, commands, subcommands, version
    }

    package init(
        arguments: [ArgumentExtension] = [],
        runnable: [String] = [],
        output: [String] = [],
        commands: [String]? = nil,
        subcommands: [String: SubcommandSource] = [:]
    ) {
        self.arguments = arguments
        self.runnable = runnable
        self.output = output
        self.commands = commands
        self.subcommands = subcommands
    }

    package init(from decoder: any Decoder) throws {
        try rejectUnknownKeys(in: decoder, allowed: ["arguments", "runnable", "output", "commands", "subcommands", "version"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.arguments = try c.decodeIfPresent([ArgumentExtension].self, forKey: .arguments) ?? []
        self.runnable = try c.decodeIfPresent([String].self, forKey: .runnable) ?? []
        self.output = try c.decodeIfPresent([String].self, forKey: .output) ?? []
        self.commands = try c.decodeIfPresent([String].self, forKey: .commands)
        self.subcommands = try c.decodeIfPresent([String: SubcommandSource].self, forKey: .subcommands) ?? [:]
        try validateSchemaVersion(try c.decodeIfPresent(Int.self, forKey: .version), in: c, key: .version)
    }

    package static func decode(from data: Data) throws -> CommandExtensions {
        try JSONDecoder().decode(CommandExtensions.self, from: data)
    }
}

package struct ArgumentExtension: Decodable, Sendable, Hashable {
    /// The dotted path to the argument, such as `--create.archive`.
    package var path: String
    /// The Swift type to use for the argument: `string`, `file`, `int`, `double`, `bool`, `date`, `uuid`, `url`, or any dotted type name such as `MyApp.Level`.
    package var type: String?
    /// How an option's value is spelled: `separate`, `equals`, or `joined`.
    package var style: String?
    /// How a `date` argument is written: `iso8601` (the default), `date`, or `unix`.
    package var format: String?
    /// The Swift name for the argument, replacing the one derived from its names. Use it when
    /// two arguments would get the same name, or one would clash with a member of the generated type.
    package var name: String?

    private enum CodingKeys: String, CodingKey {
        case path, type, style, format, name
    }

    package init(from decoder: any Decoder) throws {
        try rejectUnknownKeys(in: decoder, allowed: ["path", "type", "style", "format", "name"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.path = try c.decode(String.self, forKey: .path)
        self.type = try c.decodeIfPresent(String.self, forKey: .type)
        self.style = try c.decodeIfPresent(String.self, forKey: .style)
        self.format = try c.decodeIfPresent(String.self, forKey: .format)
        self.name = try c.decodeIfPresent(String.self, forKey: .name)
    }
}
