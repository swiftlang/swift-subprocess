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

package enum AccessLevel: String, Sendable, Hashable {
    case `public`
    case `package`
    case `internal`
}

package struct GeneratorOptions: Sendable, Hashable {
    /// The type that namespaces every generated command, such as `Commands`.
    package var namespace: String
    /// The access level of the generated declarations.
    package var access: AccessLevel
    /// Whether to declare the namespace enum. Turn this off when the namespace
    /// is declared elsewhere, or when generating several files for one module.
    package var declareNamespace: Bool
    /// Whether to also generate commands and arguments the tool marks as hidden.
    package var includeHidden: Bool
    /// For each tool, the dotted command paths to generate; a tool that is absent generates everything.
    package var commands: [String: [String]]
    /// Modules to import into the generated source, for the custom types an extension file names.
    package var imports: [String]

    package init(
        namespace: String = "Commands",
        access: AccessLevel = .public,
        declareNamespace: Bool = true,
        includeHidden: Bool = false,
        commands: [String: [String]] = [:],
        imports: [String] = []
    ) {
        self.namespace = namespace
        self.access = access
        self.declareNamespace = declareNamespace
        self.includeHidden = includeHidden
        self.commands = commands
        self.imports = imports
    }
}

package struct ToolDefinition: Sendable, Hashable {
    package var info: ToolInfo
    package var extensions: CommandExtensions

    package init(info: ToolInfo, extensions: CommandExtensions = CommandExtensions()) {
        self.info = info
        self.extensions = extensions
    }
}

package enum GeneratorError: Swift.Error, Equatable, CustomStringConvertible {
    case argumentHasNoName(command: String)
    case optionHasNoSpelling(command: String, argument: String)
    case invalidArgumentType(command: String, path: String, type: String)
    case unknownDateFormat(command: String, path: String, format: String)
    case formatRequiresADate(command: String, path: String)
    case invalidImport(module: String)
    case unknownOptionStyle(command: String, path: String, style: String)
    case styleRequiresAnOption(command: String, path: String)
    case unknownCommand(tool: String, path: String)
    case invalidNamespace(namespace: String, reason: String)
    case nameCollision(command: String, name: String, first: String, second: String)
    case unusableName(command: String, spelling: String)
    case toolCollision(name: String, first: String, second: String)
    case unknownExtensionPath(tool: String, kind: String, path: String)
    case unsupportedParsingStrategy(command: String, argument: String, strategy: String)
    case hiddenSelection(tool: String, path: String)

    private static func nameCollisionMessage(command: String, name: String, first: String, second: String) -> String {
        let base = "'\(command)' would declare '\(name)' twice, for \(first) and for \(second)."
        guard let path = Self.argumentPath(command: command, summary: second) else {
            return base
                + " Leave a subcommand out with \"commands\", or give an argument another name with a \"name\" entry in the tool's -ext.json."
        }
        return base
            + " Give the argument another name with an arguments entry in the tool's -ext.json, such as {\"path\": \"\(path)\", \"name\": \"another\"}, or leave a subcommand out with \"commands\"."
    }

    /// The extension path that addresses the argument a collision summary describes, if it describes one.
    private static func argumentPath(command: String, summary: String) -> String? {
        guard let open = summary.firstIndex(of: "'"), let close = summary.lastIndex(of: "'"), open < close else {
            return nil
        }
        let kind = String(summary.prefix(while: { $0 != " " }))
        guard ["option", "flag", "positional"].contains(kind) else { return nil }
        var name = String(summary[summary.index(after: open)..<close])
        if name.hasPrefix("<") && name.hasSuffix(">") {
            name = String(name.dropFirst().dropLast())
        }
        let segments = command.split(separator: " ").dropFirst().map(String.init) + [name]
        return segments.joined(separator: ".")
    }

    package var description: String {
        switch self {
        case .argumentHasNoName(let command):
            "An argument of '\(command)' has no value name or option name to derive a Swift name from."
        case .optionHasNoSpelling(let command, let argument):
            "The option or flag '\(argument)' of '\(command)' has no names, so its command-line spelling is unknown."
        case .invalidArgumentType(let command, let path, let type):
            "The type '\(type)' for '\(path)' of '\(command)' is not a Swift type name. Use string, file, int, double, bool, date, uuid, url, or a dotted identifier such as 'MyApp.Level'."
        case .unknownDateFormat(let command, let path, let format):
            "The format '\(format)' for '\(path)' of '\(command)' is not one of \(DateFormat.allCases.map(\.rawValue).joined(separator: ", "))."
        case .formatRequiresADate(let command, let path):
            "'\(path)' of '\(command)' is not a date, so it can't have a format."
        case .invalidImport(let module):
            "The import '\(module)' is not a module name. Use an identifier such as 'MyApp' or a dotted one such as 'MyApp.Support'."
        case .unknownOptionStyle(let command, let path, let style):
            "The style '\(style)' for '\(path)' of '\(command)' is not one of \(OptionStyle.allCases.map(\.rawValue).joined(separator: ", "))."
        case .styleRequiresAnOption(let command, let path):
            "'\(path)' of '\(command)' is not an option, so it can't have a style."
        case .unknownCommand(let tool, let path):
            "The command selection '\(path)' for '\(tool)' matches no command of that tool."
        case .invalidNamespace(let namespace, let reason):
            "The namespace '\(namespace)' is not usable: \(reason)."
        case .unusableName(let command, let spelling):
            "'\(command)' has a name made of '\(spelling)', which has no letters or digits, so no Swift name can be derived from it. Give an argument another name with a \"name\" entry in the tool's -ext.json, or leave a subcommand out with \"commands\"."
        case .toolCollision(let name, let first, let second):
            "The tools '\(first)' and '\(second)' would both declare '\(name)'."
        case .unknownExtensionPath(let tool, let kind, let path):
            "The \(kind) entry '\(path)' in the extension file of '\(tool)' matches nothing in that tool."
        case .unsupportedParsingStrategy(let command, let argument, let strategy):
            "The argument '\(argument)' of '\(command)' uses the parsing strategy '\(strategy)', which the generator doesn't support yet, so the command line it generates could be wrong."
        case .hiddenSelection(let tool, let path):
            "The command selection '\(path)' for '\(tool)' names a hidden command. Set includeHidden to generate hidden commands."
        case .nameCollision(let command, let name, let first, let second):
            Self.nameCollisionMessage(command: command, name: name, first: first, second: second)
        }
    }
}

/// Generates Swift source declaring a typed command for each tool.
package func generateTypedCommands(
    for tools: [ToolDefinition],
    options: GeneratorOptions = GeneratorOptions()
) throws -> String {
    try validateNamespace(options)
    try validateImports(options)
    var emitter = Emitter(options: options)
    let sortedTools = tools.sorted(by: { $0.info.command.commandName < $1.info.command.commandName })
    try validateToolNames(sortedTools)
    for tool in sortedTools {
        try emitter.emitTool(tool)
    }

    let importKeyword = options.access == .internal ? "import" : "\(options.access.rawValue) import"
    var seenImports: Set<String> = []
    let extraImports = options.imports.filter { seenImports.insert($0).inserted }
    var header = SourceWriter()
    header.line("// Generated by generate-typed-commands. Do not edit.")
    header.line("// swift-format-ignore-file")
    header.blank()
    header.line("\(importKeyword) Subprocess")
    header.line("\(importKeyword) SubprocessCommands")
    if emitter.usesFilePath {
        header.line("#if canImport(System)")
        header.line("\(importKeyword) System")
        header.line("#else")
        header.line("\(importKeyword) SystemPackage")
        header.line("#endif")
    }
    if emitter.usesFoundation {
        header.line("\(importKeyword) Foundation")
    }
    for module in extraImports {
        header.line("\(importKeyword) \(module)")
    }
    if options.declareNamespace {
        header.blank()
        header.line("\(options.access.rawValue) enum \(options.namespace) {}")
    }

    return header.text + "\n" + emitter.writer.text
}

/// Rejects an import that isn't a (dotted) module name, so a typo can't produce source that doesn't parse.
private func validateImports(_ options: GeneratorOptions) throws {
    for module in options.imports where !ArgumentValueType.isDottedIdentifier(module) {
        throw GeneratorError.invalidImport(module: module)
    }
}

/// Rejects a namespace that isn't a (dotted) Swift identifier, which would otherwise
/// produce source that fails to compile somewhere unrelated.
private func validateNamespace(_ options: GeneratorOptions) throws {
    let components = options.namespace.split(separator: ".", omittingEmptySubsequences: false)
    for component in components {
        guard let first = component.first, first.isLetter || first == "_",
            component.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" })
        else {
            throw GeneratorError.invalidNamespace(
                namespace: options.namespace,
                reason: "'\(component)' is not a Swift identifier"
            )
        }
        if Naming.keywords.contains(String(component)) {
            throw GeneratorError.invalidNamespace(
                namespace: options.namespace,
                reason: "'\(component)' is a Swift keyword"
            )
        }
    }
    if options.declareNamespace && components.count > 1 {
        throw GeneratorError.invalidNamespace(
            namespace: options.namespace,
            reason: "a nested namespace can't be declared; it must already exist, so use --no-namespace-declaration"
        )
    }
}

/// Rejects tools that would declare the same function or type, which would otherwise be a
/// redeclaration error in the generated source.
private func validateToolNames(_ tools: [ToolDefinition]) throws {
    var types: [String: String] = [:]
    var functions: [String: String] = [:]
    for tool in tools {
        let name = tool.info.command.commandName
        let typeName = Naming.typeName(forCommand: name)
        if let first = types[typeName] {
            throw GeneratorError.toolCollision(name: typeName, first: first, second: name)
        }
        types[typeName] = name
        let functionName = Naming.identifier(Naming.lowerCamel(name))
        if let first = functions[functionName] {
            throw GeneratorError.toolCollision(name: functionName, first: first, second: name)
        }
        functions[functionName] = name
    }
}

private struct CommandContext {
    var command: CommandInfo
    /// Raw command names of the subcommands below the tool; empty for the tool itself.
    var path: [String]
    var typeName: String
    var parentTypeName: String?
}

private struct ArgumentModel {
    var name: String
    var type: String
    /// The command-line spelling of an option or flag; `nil` for positionals.
    var token: String?
    var info: ArgumentInfo
    var style: OptionStyle
    /// How the argument is described in a diagnostic, such as `option '--output'`.
    var summary: String
    /// Further long names of an option or flag, each of which gets a case of its own.
    var aliases: [Alias]
    /// How a `Date` value is written; `nil` for every other type.
    var dateFormat: DateFormat? = nil
}

/// An additional long name of an option or flag.
private struct Alias {
    var name: String
    var token: String
    var summary: String
}

private struct Emitter {
    let options: GeneratorOptions
    var writer = SourceWriter()
    var usesFilePath = false
    var usesFoundation = false

    var access: String { self.options.access.rawValue + " " }

    mutating func emitTool(_ tool: ToolDefinition) throws {
        let root = tool.info.command
        try self.validateSelection(for: tool)
        try self.validateExtensionPaths(for: tool)
        guard !Naming.words(root.commandName).isEmpty else {
            throw GeneratorError.unusableName(command: root.commandName, spelling: root.commandName)
        }
        self.writer.blank()
        self.writer.open("extension \(self.options.namespace) {")
        try self.emit(
            CommandContext(
                command: root,
                path: [],
                typeName: Naming.typeName(forCommand: root.commandName),
                parentTypeName: nil
            ),
            tool: tool
        )
        self.writer.close()
    }

    mutating func emit(_ context: CommandContext, tool: ToolDefinition) throws {
        let command = context.command
        let typeName = context.typeName
        let display = ([tool.info.command.commandName] + context.path).joined(separator: " ")

        var positionals: [ArgumentModel] = []
        var optionModels: [ArgumentModel] = []
        for argument in command.arguments where self.options.includeHidden || argument.shouldDisplay {
            let model = try Self.model(for: argument, context: context, tool: tool, display: display)
            if model.type == "FilePath" {
                self.usesFilePath = true
            }
            if ["Date", "UUID", "URL"].contains(model.type) {
                self.usesFoundation = true
            }
            if argument.kind == .positional {
                positionals.append(model)
            } else {
                optionModels.append(model)
            }
        }

        let children = command.subcommands.filter {
            self.shouldGenerate($0, path: context.path + [$0.commandName], in: tool)
        }
        try Self.validateNames(
            command: display,
            isRoot: context.parentTypeName == nil,
            positionals: positionals,
            options: optionModels,
            children: children
        )

        // The factory: a static function for the tool, an instance function on the parent otherwise.
        let functionName = Naming.identifier(Naming.lowerCamel(command.commandName))
        var factoryParameters: [String] = []
        var initializerArguments: [String] = []
        if context.parentTypeName == nil {
            factoryParameters.append("executable: Executable = \(typeName).defaultExecutable")
            initializerArguments.append("executable: executable")
        } else {
            initializerArguments.append("parent: self")
        }
        if !optionModels.isEmpty {
            factoryParameters.append("_ options: \(typeName).Option...")
            initializerArguments.append("options: options")
        }
        for positional in positionals {
            factoryParameters.append(Self.parameter(positional))
            initializerArguments.append("\(positional.name): \(positional.name)")
        }

        if let doc = Self.doc(command.abstract) {
            self.writer.line("/// \(doc)")
        }
        let staticKeyword = context.parentTypeName == nil ? "static " : ""
        self.writer.signature(
            head: "\(self.access)\(staticKeyword)func \(functionName)(",
            parameters: factoryParameters,
            tail: ") -> \(typeName) {"
        )
        self.writer.indent()
        self.writer.line("\(typeName)(\(initializerArguments.joined(separator: ", ")))")
        self.writer.dedent()
        self.writer.line("}")
        self.writer.blank()

        // The command type.
        let key = context.path.isEmpty ? "." : context.path.joined(separator: ".")
        var inherited: [String] = []
        // A command that can be run as written is runnable by default: one with no subcommands, or one
        // that runs a default subcommand. The extension file adds the others, such as a parent.
        let runsAsWritten = command.subcommands.isEmpty || command.defaultSubcommand != nil
        if runsAsWritten || tool.extensions.output.contains(key) {
            inherited.append("OutputCommand")
        } else if tool.extensions.runnable.contains(key) {
            inherited.append("Command")
        }
        inherited.append("Sendable")

        self.writer.open("\(self.access)struct \(typeName): \(inherited.joined(separator: ", ")) {")

        if let parent = context.parentTypeName {
            self.writer.line("\(self.access)let parent: \(parent)")
        } else {
            self.writer.line("\(self.access)static var defaultExecutable: Executable { .name(\(Self.literal(command.commandName))) }")
            self.writer.blank()
            self.writer.line("\(self.access)var executable: Executable")
        }
        if !optionModels.isEmpty {
            self.writer.line("\(self.access)var options: [Option]")
        }
        for positional in positionals {
            self.writer.line("\(self.access)var \(positional.name): \(Self.storedType(positional))")
        }

        if !optionModels.isEmpty {
            self.emitOptionEnum(optionModels)
        }

        // Initializer.
        var initParameters: [String] = []
        var assignments: [String] = []
        if let parent = context.parentTypeName {
            initParameters.append("parent: \(parent)")
            assignments.append("self.parent = parent")
        } else {
            initParameters.append("executable: Executable = \(typeName).defaultExecutable")
            assignments.append("self.executable = executable")
        }
        if !optionModels.isEmpty {
            initParameters.append("options: [Option] = []")
            assignments.append("self.options = options")
        }
        for positional in positionals {
            initParameters.append(Self.parameter(positional))
            assignments.append("self.\(positional.name) = \(positional.name)")
        }
        self.writer.blank()
        self.writer.signature(head: "init(", parameters: initParameters, tail: ") {")
        self.writer.indent()
        for assignment in assignments {
            self.writer.line(assignment)
        }
        self.writer.dedent()
        self.writer.line("}")

        // Command-line arguments.
        let mutates = !optionModels.isEmpty || !positionals.isEmpty
        let initial =
            context.parentTypeName == nil
            ? "[]"
            : "self.parent.commandArguments() + [\(Self.literal(command.commandName))]"
        self.writer.blank()
        self.writer.open("func commandArguments() -> [String] {")
        self.writer.line("\(mutates ? "var" : "let") arguments: [String] = \(initial)")
        if !optionModels.isEmpty {
            self.writer.open("for option in self.options {")
            self.writer.line("arguments += option.arguments()")
            self.writer.close()
        }
        for positional in positionals {
            let name = positional.name
            switch (positional.info.isRepeating, positional.info.isOptional) {
            case (true, _):
                self.writer.line("arguments += self.\(name).map { \(Self.render(positional, "$0")) }")
            case (false, true):
                self.writer.line("if let value = self.\(name) { arguments.append(\(Self.render(positional, "value"))) }")
            case (false, false):
                self.writer.line("arguments.append(\(Self.render(positional, "self.\(name)")))")
            }
        }
        self.writer.line("return arguments")
        self.writer.close()

        // The summary shown in errors: the command, its subcommands and the names of the options
        // and flags that are set, never an option's value or a positional argument.
        let summaryInitial =
            context.parentTypeName == nil
            ? "[]"
            : "self.parent.summaryComponents() + [\(Self.literal(command.commandName))]"
        self.writer.blank()
        self.writer.open("func summaryComponents() -> [String] {")
        self.writer.line("\(optionModels.isEmpty ? "let" : "var") components: [String] = \(summaryInitial)")
        if !optionModels.isEmpty {
            self.writer.open("for option in self.options {")
            self.writer.line("components.append(option.spelling())")
            self.writer.close()
        }
        self.writer.line("return components")
        self.writer.close()
        self.writer.blank()
        self.writer.open("\(self.access)var invocationSummary: String {")
        self.writer.line(
            "([String(describing: self.configuration().executable)] + self.summaryComponents()).joined(separator: \" \")"
        )
        self.writer.close()

        // Configuration.
        self.writer.blank()
        self.writer.open("\(self.access)func configuration() -> Configuration {")
        if context.parentTypeName == nil {
            self.writer.line("Configuration(")
            self.writer.indent()
            self.writer.line("executable: self.executable,")
            self.writer.line("arguments: Arguments(self.commandArguments())")
            self.writer.dedent()
            self.writer.line(")")
        } else {
            self.writer.line("var configuration = self.parent.configuration()")
            self.writer.line("configuration.arguments = Arguments(self.commandArguments())")
            self.writer.line("return configuration")
        }
        self.writer.close()

        // Subcommands.
        for child in children {
            self.writer.blank()
            try self.emit(
                CommandContext(
                    command: child,
                    path: context.path + [child.commandName],
                    typeName: Naming.typeName(forCommand: child.commandName),
                    parentTypeName: typeName
                ),
                tool: tool
            )
        }

        self.writer.close()
    }

    private mutating func emitOptionEnum(_ models: [ArgumentModel]) {
        self.writer.blank()
        self.writer.open("\(self.access)enum Option: Sendable, Hashable {")
        for model in models {
            if let doc = Self.doc(model.info.abstract) {
                self.writer.line("/// \(doc)")
            }
            self.writer.line(model.info.kind == .flag ? "case \(model.name)" : "case \(model.name)(\(model.type))")
            for alias in model.aliases {
                self.writer.line("/// Spelled `\(alias.token)`.")
                self.writer.line(
                    model.info.kind == .flag ? "case \(alias.name)" : "case \(alias.name)(\(model.type))"
                )
            }
        }
        self.writer.blank()
        self.writer.open("func arguments() -> [String] {")
        self.writer.line("switch self {")
        for model in models {
            let token = Self.literal(model.token ?? "")
            if model.info.kind == .flag {
                self.writer.line("case .\(model.name):")
                self.writer.indent()
                self.writer.line("return [\(token)]")
            } else {
                self.writer.line("case .\(model.name)(let value):")
                self.writer.indent()
                switch model.style {
                case .separate:
                    self.writer.line("return [\(token), \(Self.render(model, "value"))]")
                case .equals:
                    let equalsToken = Self.literal((model.token ?? "") + "=")
                    self.writer.line("return [\(equalsToken) + \(Self.render(model, "value"))]")
                case .joined:
                    self.writer.line("return [\(token) + \(Self.render(model, "value"))]")
                }
            }
            self.writer.dedent()
        }
        for model in models {
            for alias in model.aliases {
                let token = Self.literal(alias.token)
                if model.info.kind == .flag {
                    self.writer.line("case .\(alias.name):")
                    self.writer.indent()
                    self.writer.line("return [\(token)]")
                } else {
                    self.writer.line("case .\(alias.name)(let value):")
                    self.writer.indent()
                    switch model.style {
                    case .separate:
                        self.writer.line("return [\(token), \(Self.render(model, "value"))]")
                    case .equals:
                        self.writer.line("return [\(Self.literal(alias.token + "=")) + \(Self.render(model, "value"))]")
                    case .joined:
                        self.writer.line("return [\(token) + \(Self.render(model, "value"))]")
                    }
                }
                self.writer.dedent()
            }
        }
        self.writer.line("}")
        self.writer.close()

        self.writer.blank()
        self.writer.open("func spelling() -> String {")
        self.writer.line("switch self {")
        for model in models {
            self.writer.line("case .\(model.name): return \(Self.literal(model.token ?? ""))")
            for alias in model.aliases {
                self.writer.line("case .\(alias.name): return \(Self.literal(alias.token))")
            }
        }
        self.writer.line("}")
        self.writer.close()
        self.writer.close()
    }

    /// Whether a subcommand is generated: it must be visible (or hidden ones requested)
    /// and, when the tool has a selection, be selected, an ancestor of a selected
    /// command, or a descendant of one.
    private func shouldGenerate(_ child: CommandInfo, path: [String], in tool: ToolDefinition) -> Bool {
        guard self.options.includeHidden || child.shouldDisplay else { return false }
        guard let selectors = (tool.extensions.commands ?? self.options.commands[tool.info.command.commandName]) else { return true }

        let dotted = path.joined(separator: ".")
        return selectors.contains { selector in
            dotted == selector || dotted.hasPrefix(selector + ".") || selector.hasPrefix(dotted + ".")
        }
    }

    /// Rejects extension entries that match nothing in the tool, so a typo can't silently do nothing.
    ///
    /// Hidden commands and arguments count, because an entry may refer to one that is only
    /// generated when `includeHidden` is set.
    private func validateExtensionPaths(for tool: ToolDefinition) throws {
        let name = tool.info.command.commandName
        var commands: Set<String> = ["."]
        var arguments: Set<String> = []
        func collect(_ command: CommandInfo, path: [String]) {
            for argument in command.arguments {
                if let base = argument.valueName ?? argument.preferredName?.name ?? argument.names.first?.name {
                    arguments.insert((path + [base]).joined(separator: "."))
                }
                for name in argument.names {
                    arguments.insert((path + [Self.spelling(name)]).joined(separator: "."))
                }
            }
            for child in command.subcommands {
                let childPath = path + [child.commandName]
                commands.insert(childPath.joined(separator: "."))
                collect(child, path: childPath)
            }
        }
        collect(tool.info.command, path: [])

        for entry in tool.extensions.arguments where !arguments.contains(entry.path) {
            throw GeneratorError.unknownExtensionPath(tool: name, kind: "arguments", path: entry.path)
        }
        for path in tool.extensions.runnable where !commands.contains(path) {
            throw GeneratorError.unknownExtensionPath(tool: name, kind: "runnable", path: path)
        }
        for path in tool.extensions.output where !commands.contains(path) {
            throw GeneratorError.unknownExtensionPath(tool: name, kind: "output", path: path)
        }
    }

    /// Rejects a selection naming a command the tool doesn't have, so a typo can't
    /// silently generate nothing.
    private func validateSelection(for tool: ToolDefinition) throws {
        let name = tool.info.command.commandName
        guard let selectors = (tool.extensions.commands ?? self.options.commands[name]) else { return }

        var known: Set<String> = []
        var hidden: Set<String> = []
        func collect(_ command: CommandInfo, path: [String], shown: Bool) {
            for child in command.subcommands {
                let childPath = path + [child.commandName]
                let childShown = shown && (self.options.includeHidden || child.shouldDisplay)
                known.insert(childPath.joined(separator: "."))
                if !childShown {
                    hidden.insert(childPath.joined(separator: "."))
                }
                collect(child, path: childPath, shown: childShown)
            }
        }
        collect(tool.info.command, path: [], shown: true)

        for selector in selectors {
            if !known.contains(selector) {
                throw GeneratorError.unknownCommand(tool: name, path: selector)
            }
            if hidden.contains(selector) {
                throw GeneratorError.hiddenSelection(tool: name, path: selector)
            }
        }
    }

    /// Rejects names that would make the generated source declare the same thing twice:
    /// arguments, subcommands, and the members the generated code itself uses.
    private static func validateNames(
        command: String,
        isRoot: Bool,
        positionals: [ArgumentModel],
        options: [ArgumentModel],
        children: [CommandInfo]
    ) throws {
        func claim(_ name: String, for summary: String, in names: inout [String: String]) throws {
            if let first = names[name] {
                throw GeneratorError.nameCollision(command: command, name: name, first: first, second: summary)
            }
            names[name] = summary
        }

        for child in children where Naming.words(child.commandName).isEmpty {
            throw GeneratorError.unusableName(command: command, spelling: child.commandName)
        }

        // Members of the command type.
        var members: [String: String] = [
            "configuration": "generated method 'configuration()'",
            "commandArguments": "generated method 'commandArguments()'",
            "summaryComponents": "generated method 'summaryComponents()'",
            "invocationSummary": "generated property 'invocationSummary'",
        ]
        let owner = isRoot ? "executable" : "parent"
        members[owner] = "generated property '\(owner)'"
        if !options.isEmpty {
            members["options"] = "generated property 'options'"
        }
        for positional in positionals {
            try claim(positional.name, for: positional.summary, in: &members)
        }
        for child in children {
            let factory = Naming.identifier(Naming.lowerCamel(child.commandName))
            try claim(factory, for: "subcommand '\(child.commandName)'", in: &members)
        }

        // Cases of the nested option type, which has an `arguments()` method of its own.
        var cases: [String: String] = [
            "arguments": "generated method 'arguments()'",
            "spelling": "generated method 'spelling()'",
        ]
        for option in options {
            try claim(option.name, for: option.summary, in: &cases)
            for alias in option.aliases {
                try claim(alias.name, for: alias.summary, in: &cases)
            }
        }

        // Types nested in the command type.
        var types: [String: String] = [:]
        for child in children {
            try claim(Naming.typeName(forCommand: child.commandName), for: "subcommand '\(child.commandName)'", in: &types)
        }
    }

    private static func summary(of argument: ArgumentInfo, base: String, token: String?) -> String {
        if argument.kind == .positional {
            return "positional '<\(base)>'"
        }
        return "\(argument.kind == .flag ? "flag" : "option") '\(token ?? base)'"
    }

    // MARK: - Helpers

    private static func model(
        for argument: ArgumentInfo,
        context: CommandContext,
        tool: ToolDefinition,
        display: String
    ) throws -> ArgumentModel {
        guard let base = argument.valueName ?? argument.preferredName?.name ?? argument.names.first?.name else {
            throw GeneratorError.argumentHasNoName(command: display)
        }
        guard argument.parsingStrategy == "default" else {
            throw GeneratorError.unsupportedParsingStrategy(
                command: display,
                argument: base,
                strategy: argument.parsingStrategy
            )
        }

        var token: String?
        if argument.kind != .positional {
            guard let name = argument.preferredName ?? argument.names.first else {
                throw GeneratorError.optionHasNoSpelling(command: display, argument: base)
            }
            token = self.spelling(name)
        }

        let extensionPath = (context.path + [argument.valueName ?? base]).joined(separator: ".")
        let spellingPath = token.map { (context.path + [$0]).joined(separator: ".") }
        let adjustment =
            tool.extensions.arguments.first { entry in entry.path == spellingPath }
            ?? tool.extensions.arguments.first { entry in entry.path == extensionPath }
        let valueType = try ArgumentValueType(resolving: adjustment?.type, command: display, path: adjustment?.path ?? extensionPath)
        let dateFormat = try DateFormat(
            resolving: adjustment?.format,
            for: valueType,
            command: display,
            path: adjustment?.path ?? extensionPath
        )
        let style = try OptionStyle(
            resolving: adjustment?.style,
            kind: argument.kind,
            command: display,
            path: adjustment?.path ?? extensionPath
        )

        var aliases: [Alias] = []
        if argument.kind != .positional {
            var seen: Set<String> = Set((argument.preferredName ?? argument.names.first).map { [$0.name] } ?? [])
            for name in argument.names where name.kind != .short {
                guard seen.insert(name.name).inserted else { continue }
                let spelled = self.spelling(name)
                let aliasPath = (context.path + [spelled]).joined(separator: ".")
                let aliasName = tool.extensions.arguments.first { $0.path == aliasPath }?.name ?? name.name
                guard !Naming.words(aliasName).isEmpty else {
                    throw GeneratorError.unusableName(command: display, spelling: aliasName)
                }
                aliases.append(
                    Alias(
                        name: Naming.identifier(Naming.lowerCamel(aliasName)),
                        token: spelled,
                        summary: "\(argument.kind == .flag ? "flag" : "option") '\(spelled)'"
                    )
                )
            }
        }
        let chosen = adjustment?.name ?? base
        guard !Naming.words(chosen).isEmpty else {
            throw GeneratorError.unusableName(command: display, spelling: chosen)
        }

        return ArgumentModel(
            name: Naming.identifier(Naming.lowerCamel(adjustment?.name ?? base)),
            type: valueType.swiftType,
            token: token,
            info: argument,
            style: style,
            summary: Self.summary(of: argument, base: base, token: token),
            aliases: aliases,
            dateFormat: dateFormat
        )
    }

    private static func spelling(_ name: NameInfo) -> String {
        switch name.kind {
        case .long: "--" + name.name
        case .short, .longWithSingleDash: "-" + name.name
        }
    }

    private static func parameter(_ model: ArgumentModel) -> String {
        switch (model.info.isRepeating, model.info.isOptional) {
        case (true, true): "\(model.name): [\(model.type)] = []"
        case (true, false): "\(model.name): [\(model.type)]"
        case (false, true): "\(model.name): \(model.type)? = nil"
        case (false, false): "\(model.name): \(model.type)"
        }
    }

    private static func storedType(_ model: ArgumentModel) -> String {
        if model.info.isRepeating {
            return "[\(model.type)]"
        }
        return model.info.isOptional ? "\(model.type)?" : model.type
    }

    /// The Swift expression that writes `value` on the command line. Every value is rendered with
    /// `String(describing:)`, except a `Date`, whose description is not a format a tool can read.
    private static func render(_ model: ArgumentModel, _ value: String) -> String {
        switch model.dateFormat {
        case nil: "String(describing: \(value))"
        case .iso8601: "\(value).formatted(.iso8601)"
        case .date: "\(value).formatted(.iso8601.year().month().day())"
        case .unix: "String(Int(\(value).timeIntervalSince1970))"
        }
    }

    private static func doc(_ text: String?) -> String? {
        guard let text else { return nil }
        let flattened = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return flattened.isEmpty ? nil : flattened
    }

    private static func literal(_ value: String) -> String {
        var result = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            case "\0": result += "\\0"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    result += "\\u{\(String(scalar.value, radix: 16))}"
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result + "\""
    }
}
