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

/// The contents of a target's `subprocess-commands.json`.
///
/// ```json
/// {
///   "namespace": "SystemCommand",
///   "access": "public",
///   "declareNamespace": true,
///   "include": ["Commands/*.json"],
///   "exclude": ["Commands/experimental-*.json"]
/// }
/// ```
///
/// Patterns are relative to the directory containing the configuration file.
package struct GeneratorConfiguration: Decodable, Sendable, Hashable {
    package static let fileName = "subprocess-commands.json"
    package static let defaultInclude = ["**/*.json"]

    package var namespace: String?
    /// Kept as a string so an invalid value is reported with the same error as the command line.
    package var access: String?
    package var declareNamespace: Bool?
    package var includeHidden: Bool?
    /// For each tool, the dotted command paths to generate; a tool that is absent generates everything.
    package var commands: [String: [String]]
    package var include: [String]
    package var exclude: [String]
    /// Modules to import into the generated source, for the custom types an extension file names.
    package var imports: [String]

    private enum CodingKeys: String, CodingKey {
        case namespace, access, declareNamespace, includeHidden, include, exclude, commands, imports, version
    }

    package init(
        namespace: String? = nil,
        access: String? = nil,
        declareNamespace: Bool? = nil,
        includeHidden: Bool? = nil,
        include: [String] = [],
        exclude: [String] = [],
        commands: [String: [String]] = [:],
        imports: [String] = []
    ) {
        self.namespace = namespace
        self.access = access
        self.declareNamespace = declareNamespace
        self.includeHidden = includeHidden
        self.include = include
        self.exclude = exclude
        self.commands = commands
        self.imports = imports
    }

    package init(from decoder: any Decoder) throws {
        try rejectUnknownKeys(
            in: decoder,
            allowed: ["namespace", "access", "declareNamespace", "includeHidden", "include", "exclude", "commands", "imports", "version"]
        )
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.namespace = try c.decodeIfPresent(String.self, forKey: .namespace)
        self.access = try c.decodeIfPresent(String.self, forKey: .access)
        self.declareNamespace = try c.decodeIfPresent(Bool.self, forKey: .declareNamespace)
        self.includeHidden = try c.decodeIfPresent(Bool.self, forKey: .includeHidden)
        self.include = try c.decodeIfPresent([String].self, forKey: .include) ?? []
        self.exclude = try c.decodeIfPresent([String].self, forKey: .exclude) ?? []
        self.commands = try c.decodeIfPresent([String: [String]].self, forKey: .commands) ?? [:]
        self.imports = try c.decodeIfPresent([String].self, forKey: .imports) ?? []
        try validateSchemaVersion(try c.decodeIfPresent(Int.self, forKey: .version), in: c, key: .version)
    }

    package static func decode(from data: Data) throws -> GeneratorConfiguration {
        try JSONDecoder().decode(GeneratorConfiguration.self, from: data)
    }

    /// Whether the file at `relativePath` should be treated as a tool description.
    ///
    /// The configuration file itself is never a tool description, and `exclude`
    /// takes precedence over `include`.
    package func includes(_ relativePath: String) -> Bool {
        if relativePath.split(separator: "/").last.map(String.init) == Self.fileName {
            return false
        }
        let patterns = self.include.isEmpty ? Self.defaultInclude : self.include
        let included = patterns.contains { Glob.matches(pattern: $0, path: relativePath) }
        let excluded = self.exclude.contains { Glob.matches(pattern: $0, path: relativePath) }
        return included && !excluded
    }
}
