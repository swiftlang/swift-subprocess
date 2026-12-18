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

package enum InvocationError: Swift.Error, Equatable, CustomStringConvertible {
    case missingValue(option: String)
    case unknownOption(String)
    case invalidAccessLevel(String)
    case missingOutputFile
    case noInputFiles
    case notAJSONFile(String)
    case unreadable(path: String, reason: String)
    case invalid(path: String, reason: String)
    case compositionCycle(path: String)
    case selectionInChildExtension(path: String)
    case invalidSubcommandFile(extensionFile: String, subcommand: String, file: String)
    case subcommandFile(extensionFile: String, subcommand: String, file: String, reason: String)
    case unwritable(path: String, reason: String)

    /// Whether the error is a mistake in how the command was invoked, as opposed to a problem with a file.
    var isUsageError: Bool {
        switch self {
        case .missingValue, .unknownOption, .invalidAccessLevel, .missingOutputFile, .noInputFiles:
            true
        default:
            false
        }
    }

    private static func isToolDescription(_ path: String) -> Bool {
        !path.hasSuffix("-ext.json") && !path.hasSuffix(GeneratorConfiguration.fileName)
    }

    package var description: String {
        switch self {
        case .missingValue(let option):
            "Missing a value for \(option)."
        case .unknownOption(let option):
            "Unknown option \(option)."
        case .invalidAccessLevel(let value):
            "Invalid access level '\(value)'; use public, package, or internal."
        case .missingOutputFile:
            "Missing required option --output-file."
        case .noInputFiles:
            "No input files; pass one or more <tool>.json files."
        case .notAJSONFile(let path):
            "\(path) is not a .json file."
        case .unreadable(let path, let reason):
            "Unable to read \(path): \(reason)"
        case .unwritable(let path, let reason):
            "Unable to write \(path): \(reason)"
        case .invalid(let path, let reason):
            "\(path) is not valid: \(reason)" + (Self.isToolDescription(path) ? " If it isn't a tool description, add it to \"exclude\" in \(GeneratorConfiguration.fileName)." : "")
        case .compositionCycle(let path):
            "\(path) is part of a cycle of descriptions that name each other as subcommands."
        case .selectionInChildExtension(let path):
            "The extension file of \(path) lists commands; put the selection in the driver's own extension file."
        case .subcommandFile(let extensionFile, let subcommand, let file, let reason):
            "\(extensionFile) names '\(file)' for subcommand '\(subcommand)', but \(reason)"
        case .invalidSubcommandFile(let extensionFile, let subcommand, let file):
            "\(extensionFile) names '\(file)' as the file of subcommand '\(subcommand)', but a subcommand file must be a tool description ending in .json, not an -ext.json file."
        }
    }
}

/// A parsed command line for `generate-typed-commands`.
package struct GeneratorInvocation: Sendable, Hashable {
    package static let usage = """
        OVERVIEW: Generate typed Swift commands from swift-argument-parser ToolInfo JSON.

        USAGE: generate-typed-commands --output-file <path> [options] <tool.json>...

        Each <tool>.json is the output of `<tool> --experimental-dump-help`, or a hand-written
        file in the same schema. A sibling <tool>-ext.json is read automatically when present;
        any -ext.json file passed directly is ignored.

        OPTIONS:
          --output-file <path>         Where to write the generated Swift source (required).
          --config <path>              A subprocess-commands.json. Its include/exclude patterns,
                                       relative to its directory, select which inputs are used,
                                       and its namespace/access/declareNamespace set the defaults.
          --namespace <name>           The type that namespaces the commands. (default: Commands)
          --access <level>             public, package, or internal. (default: public)
          --no-namespace-declaration   Don't declare the namespace type; it is declared elsewhere.
          --include-hidden             Also generate commands and arguments the tool marks as hidden.
          -h, --help                   Show this message.
          --                           Treat every remaining argument as an input file.

        Command-line options override the configuration file.
        """

    package var outputFile: String
    package var options: GeneratorOptions
    package var inputs: [String]
    package var configuration: GeneratorConfiguration?
    /// The directory that the configuration's patterns are relative to.
    package var configurationRoot: String?

    package init(
        outputFile: String,
        options: GeneratorOptions = GeneratorOptions(),
        inputs: [String],
        configuration: GeneratorConfiguration? = nil,
        configurationRoot: String? = nil
    ) {
        self.outputFile = outputFile
        self.options = options
        self.inputs = inputs
        self.configuration = configuration
        self.configurationRoot = configurationRoot
    }

    package static func parse(_ arguments: [String]) throws -> GeneratorInvocation {
        var outputFile: String?
        var configPath: String?
        var namespace: String?
        var access: AccessLevel?
        var declareNamespace: Bool?
        var includeHidden: Bool?
        var inputs: [String] = []

        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--output-file":
                guard let value = iterator.next() else { throw InvocationError.missingValue(option: argument) }
                outputFile = value
            case "--config":
                guard let value = iterator.next() else { throw InvocationError.missingValue(option: argument) }
                configPath = value
            case "--namespace":
                guard let value = iterator.next() else { throw InvocationError.missingValue(option: argument) }
                namespace = value
            case "--access":
                guard let value = iterator.next() else { throw InvocationError.missingValue(option: argument) }
                guard let level = AccessLevel(rawValue: value) else { throw InvocationError.invalidAccessLevel(value) }
                access = level
            case "--no-namespace-declaration":
                declareNamespace = false
            case "--include-hidden":
                includeHidden = true
            case "--":
                while let input = iterator.next() {
                    inputs.append(input)
                }
            default:
                if argument.hasPrefix("-") {
                    throw InvocationError.unknownOption(argument)
                }
                inputs.append(argument)
            }
        }

        guard let outputFile else { throw InvocationError.missingOutputFile }
        guard !inputs.isEmpty else { throw InvocationError.noInputFiles }

        // Configuration file first, then explicit command-line options on top.
        var options = GeneratorOptions()
        var configuration: GeneratorConfiguration?
        var configurationRoot: String?
        if let configPath {
            let loaded = try Self.loadConfiguration(at: configPath)
            configuration = loaded
            configurationRoot = URL(fileURLWithPath: configPath).deletingLastPathComponent().standardizedFileURL.path

            if let value = loaded.namespace {
                options.namespace = value
            }
            if let value = loaded.access {
                guard let level = AccessLevel(rawValue: value) else { throw InvocationError.invalidAccessLevel(value) }
                options.access = level
            }
            if let value = loaded.declareNamespace {
                options.declareNamespace = value
            }
            if let value = loaded.includeHidden {
                options.includeHidden = value
            }
            options.commands = loaded.commands
            options.imports = loaded.imports
        }
        if let namespace {
            options.namespace = namespace
        }
        if let access {
            options.access = access
        }
        if let declareNamespace {
            options.declareNamespace = declareNamespace
        }
        if let includeHidden {
            options.includeHidden = includeHidden
        }

        return GeneratorInvocation(
            outputFile: outputFile,
            options: options,
            inputs: inputs,
            configuration: configuration,
            configurationRoot: configurationRoot
        )
    }

    private static func loadConfiguration(at path: String) throws -> GeneratorConfiguration {
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: path))
        } catch {
            throw InvocationError.unreadable(path: path, reason: Self.message(for: error))
        }
        do {
            return try GeneratorConfiguration.decode(from: data)
        } catch {
            throw InvocationError.invalid(path: path, reason: Self.message(for: error))
        }
    }

    private static func relativePath(_ path: String, from root: String) -> String {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        let prefix = root.hasSuffix("/") ? root : root + "/"
        return standardized.hasPrefix(prefix) ? String(standardized.dropFirst(prefix.count)) : standardized
    }

    /// Reads the selected inputs, generates the source, and writes it to `outputFile`.
    ///
    /// If the configuration filters out every input, a header-only file is still
    /// written, because a build command must always produce its declared output.
    @discardableResult
    package func run() throws -> [String] {
        // A driver claims its subcommand files only if the configuration selects the driver,
        // so excluding a driver releases its children instead of silently dropping them.
        var seen: Set<String> = []
        var selected: [String] = []
        for path in self.inputs.sorted() where !path.hasSuffix("-ext.json") {
            if let configuration = self.configuration, let root = self.configurationRoot,
                !configuration.includes(Self.relativePath(path, from: root))
            {
                continue
            }
            guard path.hasSuffix(".json") else { throw InvocationError.notAJSONFile(path) }
            // The same file named twice, or under two spellings, is one input.
            guard seen.insert(Self.standardizedPath(path)).inserted else { continue }
            selected.append(path)
        }

        let claimed = try Self.claimedDescriptions(among: selected)
        var tools: [ToolDefinition] = []
        for path in selected where !claimed.contains(Self.standardizedPath(path)) {
            tools.append(try Self.loadDefinition(at: path, visiting: []))
        }

        var warnings: [String] = []
        if tools.isEmpty {
            let candidates = self.inputs.filter { !$0.hasSuffix("-ext.json") }.count
            warnings.append(
                self.configuration == nil || candidates == 0
                    ? "The inputs contain no tool descriptions, only -ext.json files, so nothing was generated."
                    : "The configuration's include and exclude patterns select none of the \(candidates) input file(s), so nothing was generated."
            )
        }

        let source = try generateTypedCommands(for: tools, options: self.options)
        do {
            try source.write(toFile: self.outputFile, atomically: true, encoding: .utf8)
        } catch {
            throw InvocationError.unwritable(path: self.outputFile, reason: Self.message(for: error))
        }
        return warnings
    }
}
