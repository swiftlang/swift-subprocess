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

/// A subcommand of a driver that is described by a file of its own, such as
/// `swift-build.json` for `swift build`.
///
/// The driver's extension file maps the name each subcommand has under the
/// driver to its source:
///
/// ```json
/// { "subcommands": { "build": { "file": "swift-build.json" } } }
/// ```
package struct SubcommandSource: Decodable, Sendable, Hashable {
    /// The description file, relative to the driver's own description.
    package var file: String
    /// Replaces the abstract in the subcommand's own description.
    package var abstract: String?
    /// Replaces whether the subcommand is shown.
    package var shouldDisplay: Bool?

    private enum CodingKeys: String, CodingKey {
        case file, abstract, shouldDisplay
    }

    package init(from decoder: any Decoder) throws {
        try rejectUnknownKeys(in: decoder, allowed: ["file", "abstract", "shouldDisplay"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.file = try c.decode(String.self, forKey: .file)
        self.abstract = try c.decodeIfPresent(String.self, forKey: .abstract)
        self.shouldDisplay = try c.decodeIfPresent(Bool.self, forKey: .shouldDisplay)
    }
}

extension GeneratorInvocation {
    /// The standardized absolute path, so a file is recognized however it was named.
    static func standardizedPath(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }

    /// The paths of the description files that other descriptions name as their
    /// subcommands. Those are consumed by their driver and not generated on their own.
    ///
    /// Descriptions that name each other can never be composed, and since each would
    /// be skipped as claimed they would never even be loaded, so a cycle among the
    /// inputs is reported here instead of silently producing nothing.
    static func claimedDescriptions(among inputs: [String]) throws -> Set<String> {
        var claimed: Set<String> = []
        var children: [String: [String]] = [:]
        for path in inputs where path.hasSuffix(".json") && !path.hasSuffix("-ext.json") {
            let extensionPath = String(path.dropLast(".json".count)) + "-ext.json"
            guard FileManager.default.fileExists(atPath: extensionPath) else { continue }

            let extensions = try Self.read(extensionPath) { try CommandExtensions.decode(from: $0) }
            let named = try extensions.subcommands.sorted(by: { $0.key < $1.key }).map { entry in
                try Self.subcommandPath(of: entry.key, source: entry.value, driverDescription: path)
            }
            claimed.formUnion(named)
            children[Self.standardizedPath(path)] = named
        }

        var finished: Set<String> = []
        func visit(_ path: String, through stack: [String]) throws {
            if stack.contains(path) {
                throw InvocationError.compositionCycle(path: path)
            }
            guard !finished.contains(path) else { return }
            for child in children[path] ?? [] {
                try visit(child, through: stack + [path])
            }
            finished.insert(path)
        }
        for path in children.keys.sorted() {
            try visit(path, through: [])
        }
        return claimed
    }

    /// Reads a tool description and its extension file, composing any subcommands
    /// that are described by files of their own into one description.
    static func loadDefinition(at path: String, visiting: [String]) throws -> ToolDefinition {
        let standardized = Self.standardizedPath(path)
        guard !visiting.contains(standardized) else {
            throw InvocationError.compositionCycle(path: path)
        }

        var info = try Self.read(path) { try ToolInfo.decode(from: $0) }
        var extensions = CommandExtensions()
        let extensionPath = String(path.dropLast(".json".count)) + "-ext.json"
        if FileManager.default.fileExists(atPath: extensionPath) {
            extensions = try Self.read(extensionPath) { try CommandExtensions.decode(from: $0) }
        }

        for (name, source) in extensions.subcommands.sorted(by: { $0.key < $1.key }) {
            let childPath = try Self.subcommandPath(of: name, source: source, driverDescription: path)
            var child: ToolDefinition
            do {
                child = try Self.loadDefinition(at: childPath, visiting: visiting + [standardized])
            } catch InvocationError.unreadable(let failing, let reason) where failing == childPath {
                throw InvocationError.subcommandFile(
                    extensionFile: extensionPath,
                    subcommand: name,
                    file: childPath,
                    reason: "it can't be read: \(reason)"
                )
            } catch InvocationError.invalid(let failing, let reason) where failing == childPath {
                throw InvocationError.subcommandFile(
                    extensionFile: extensionPath,
                    subcommand: name,
                    file: childPath,
                    reason: "it is not valid: \(reason)"
                )
            }
            if child.extensions.commands != nil {
                throw InvocationError.selectionInChildExtension(path: childPath)
            }

            // The driver decides what the subcommand is called and may restate its metadata.
            child.info.command.commandName = name
            if let abstract = source.abstract {
                child.info.command.abstract = abstract
            }
            if let shouldDisplay = source.shouldDisplay {
                child.info.command.shouldDisplay = shouldDisplay
            }

            if let existing = info.command.subcommands.firstIndex(where: { $0.commandName == name }) {
                info.command.subcommands[existing] = child.info.command
            } else {
                info.command.subcommands.append(child.info.command)
            }

            // The child's extension paths are relative to its own root; move them under its new name.
            extensions.arguments += child.extensions.arguments.map { argument in
                var prefixed = argument
                prefixed.path = name + "." + argument.path
                return prefixed
            }
            extensions.runnable += child.extensions.runnable.map { Self.prefix($0, with: name) }
            extensions.output += child.extensions.output.map { Self.prefix($0, with: name) }
        }

        return ToolDefinition(info: info, extensions: extensions)
    }

    /// The absolute path of the description file a driver names for a subcommand.
    ///
    /// The file must be a tool description: `.json`, and not an `-ext.json` file, which
    /// would otherwise be mistaken for another description's extension file.
    static func subcommandPath(
        of name: String,
        source: SubcommandSource,
        driverDescription: String
    ) throws -> String {
        guard source.file.hasSuffix(".json"), !source.file.hasSuffix("-ext.json") else {
            throw InvocationError.invalidSubcommandFile(
                extensionFile: String(driverDescription.dropLast(".json".count)) + "-ext.json",
                subcommand: name,
                file: source.file
            )
        }
        let directory = URL(fileURLWithPath: driverDescription).deletingLastPathComponent()
        return URL(fileURLWithPath: source.file, relativeTo: directory).standardizedFileURL.path
    }

    private static func prefix(_ path: String, with name: String) -> String {
        path == "." ? name : name + "." + path
    }

    private static func read<Value>(_ path: String, _ decode: (Data) throws -> Value) throws -> Value {
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: path))
        } catch {
            throw InvocationError.unreadable(path: path, reason: Self.message(for: error))
        }
        do {
            return try decode(data)
        } catch {
            throw InvocationError.invalid(path: path, reason: Self.message(for: error))
        }
    }
}
