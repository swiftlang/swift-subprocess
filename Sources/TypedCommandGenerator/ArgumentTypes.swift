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

/// The Swift type of an argument's value, chosen with `type` in the extension file.
enum ArgumentValueType: String, CaseIterable {
    case string
    case file
    case int
    case double
    case bool

    var swiftType: String {
        switch self {
        case .string: "String"
        case .file: "FilePath"
        case .int: "Int"
        case .double: "Double"
        case .bool: "Bool"
        }
    }

    /// Resolves the extension file's `type`, defaulting to `string` when absent.
    init(resolving name: String?, command: String, path: String) throws {
        guard let name else {
            self = .string
            return
        }
        guard let type = ArgumentValueType(rawValue: name) else {
            throw GeneratorError.unknownArgumentType(command: command, path: path, type: name)
        }
        self = type
    }
}

/// How an option's value is spelled on the command line, chosen with `style`
/// in the extension file.
enum OptionStyle: String, CaseIterable {
    /// `--output value`
    case separate
    /// `--output=value`
    case equals
    /// `-Ovalue`, the value directly after the option name.
    case joined

    /// Resolves the extension file's `style`, defaulting to `separate` when absent.
    init(resolving name: String?, kind: ArgumentInfo.Kind, command: String, path: String) throws {
        guard let name else {
            self = .separate
            return
        }
        guard kind == .option else {
            throw GeneratorError.styleRequiresAnOption(command: command, path: path)
        }
        guard let style = OptionStyle(rawValue: name) else {
            throw GeneratorError.unknownOptionStyle(command: command, path: path, style: name)
        }
        self = style
    }
}
