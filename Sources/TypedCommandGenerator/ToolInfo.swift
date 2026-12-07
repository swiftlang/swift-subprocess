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

// A minimal mirror of swift-argument-parser's `ToolInfoV0` schema, as produced
// by `--experimental-dump-help`. It is mirrored here so that swift-subprocess
// doesn't need a package dependency on swift-argument-parser.
//
// Decoding is deliberately lenient: absent arrays and booleans take defaults,
// which keeps hand-written JSON for programs that don't use ArgumentParser
// short.

package enum ToolInfoError: Swift.Error, Equatable, CustomStringConvertible {
    case unsupportedSerializationVersion(Int)

    package var description: String {
        switch self {
        case .unsupportedSerializationVersion(let version):
            "Unsupported ToolInfo serialization version \(version); only version \(ToolInfo.supportedSerializationVersion) is supported."
        }
    }
}

package struct ToolInfo: Decodable, Sendable, Hashable {
    package static let supportedSerializationVersion = 0

    package var serializationVersion: Int
    package var command: CommandInfo

    /// Decodes a `ToolInfo` document, rejecting unsupported schema versions
    /// before attempting to decode the rest.
    package static func decode(from data: Data) throws -> ToolInfo {
        let decoder = JSONDecoder()
        let header = try decoder.decode(Header.self, from: data)
        guard header.serializationVersion == Self.supportedSerializationVersion else {
            throw ToolInfoError.unsupportedSerializationVersion(header.serializationVersion)
        }
        return try decoder.decode(ToolInfo.self, from: data)
    }

    private struct Header: Decodable {
        var serializationVersion: Int
    }
}

package struct CommandInfo: Decodable, Sendable, Hashable {
    package var superCommands: [String]
    package var commandName: String
    package var abstract: String?
    package var discussion: String?
    package var defaultSubcommand: String?
    package var subcommands: [CommandInfo]
    package var arguments: [ArgumentInfo]
    package var shouldDisplay: Bool

    private enum CodingKeys: String, CodingKey {
        case superCommands, commandName, abstract, discussion
        case defaultSubcommand, subcommands, arguments, shouldDisplay
    }

    package init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.superCommands = try c.decodeIfPresent([String].self, forKey: .superCommands) ?? []
        self.commandName = try c.decode(String.self, forKey: .commandName)
        self.abstract = try c.decodeIfPresent(String.self, forKey: .abstract)
        self.discussion = try c.decodeIfPresent(String.self, forKey: .discussion)
        self.defaultSubcommand = try c.decodeIfPresent(String.self, forKey: .defaultSubcommand)
        self.subcommands = try c.decodeIfPresent([CommandInfo].self, forKey: .subcommands) ?? []
        self.arguments = try c.decodeIfPresent([ArgumentInfo].self, forKey: .arguments) ?? []
        self.shouldDisplay = try c.decodeIfPresent(Bool.self, forKey: .shouldDisplay) ?? true
    }
}

package struct ArgumentInfo: Decodable, Sendable, Hashable {
    package enum Kind: String, Decodable, Sendable, Hashable {
        case positional
        case option
        case flag
    }

    package var kind: Kind
    package var shouldDisplay: Bool
    package var sectionTitle: String?
    package var isOptional: Bool
    package var isRepeating: Bool
    /// Kept as an open string so newer argument-parser values don't break decoding.
    package var parsingStrategy: String
    package var names: [NameInfo]
    package var preferredName: NameInfo?
    package var valueName: String?
    package var defaultValue: String?
    package var allValueStrings: [String]
    package var allValueDescriptions: [String: String]
    package var abstract: String?
    package var discussion: String?

    private enum CodingKeys: String, CodingKey {
        case kind, shouldDisplay, sectionTitle, isOptional, isRepeating
        case parsingStrategy, names, preferredName, valueName, defaultValue
        case allValueStrings, allValueDescriptions, abstract, discussion
    }

    package init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.kind = try c.decode(Kind.self, forKey: .kind)
        self.shouldDisplay = try c.decodeIfPresent(Bool.self, forKey: .shouldDisplay) ?? true
        self.sectionTitle = try c.decodeIfPresent(String.self, forKey: .sectionTitle)
        self.isOptional = try c.decodeIfPresent(Bool.self, forKey: .isOptional) ?? false
        self.isRepeating = try c.decodeIfPresent(Bool.self, forKey: .isRepeating) ?? false
        self.parsingStrategy = try c.decodeIfPresent(String.self, forKey: .parsingStrategy) ?? "default"
        self.names = try c.decodeIfPresent([NameInfo].self, forKey: .names) ?? []
        self.preferredName = try c.decodeIfPresent(NameInfo.self, forKey: .preferredName)
        self.valueName = try c.decodeIfPresent(String.self, forKey: .valueName)
        self.defaultValue = try c.decodeIfPresent(String.self, forKey: .defaultValue)
        self.allValueStrings = try c.decodeIfPresent([String].self, forKey: .allValueStrings) ?? []
        self.allValueDescriptions = try c.decodeIfPresent([String: String].self, forKey: .allValueDescriptions) ?? [:]
        self.abstract = try c.decodeIfPresent(String.self, forKey: .abstract)
        self.discussion = try c.decodeIfPresent(String.self, forKey: .discussion)
    }
}

package struct NameInfo: Decodable, Sendable, Hashable {
    package enum Kind: String, Decodable, Sendable, Hashable {
        case short
        case long
        case longWithSingleDash
    }

    package var kind: Kind
    package var name: String
}
