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
///
/// The builtin types may be written in lowercase or as their Swift name (`file` or `FilePath`,
/// `date` or `Date`). Any other name is a type of the client's own, written as a dotted identifier
/// such as `MyApp.Level` and emitted as it is.
enum ArgumentValueType: Hashable {
    case string
    case file
    case int
    case double
    case bool
    case date
    case uuid
    case url
    /// Any other type, written as a dotted identifier such as `MyApp.Level`.
    case custom(String)

    var swiftType: String {
        switch self {
        case .string: "String"
        case .file: "FilePath"
        case .int: "Int"
        case .double: "Double"
        case .bool: "Bool"
        case .date: "Date"
        case .uuid: "UUID"
        case .url: "URL"
        case .custom(let name): name
        }
    }

    /// Resolves the extension file's `type`, defaulting to `string` when absent.
    init(resolving name: String?, command: String, path: String) throws {
        guard let name else {
            self = .string
            return
        }
        switch name {
        case "string", "String": self = .string
        case "file", "FilePath": self = .file
        case "int", "Int": self = .int
        case "double", "Double": self = .double
        case "bool", "Bool": self = .bool
        case "date", "Date": self = .date
        case "uuid", "UUID": self = .uuid
        case "url", "URL": self = .url
        default:
            guard Self.isDottedIdentifier(name) else {
                throw GeneratorError.invalidArgumentType(command: command, path: path, type: name)
            }
            self = .custom(name)
        }
    }

    /// Whether `text` is one or more ASCII identifiers separated by dots, such as `MyApp.Level`.
    ///
    /// Nothing else is accepted: no generics, optionals, arrays, or spaces, so a mistyped type
    /// can't turn into generated source that doesn't parse.
    static func isDottedIdentifier(_ text: String) -> Bool {
        text.unicodeScalars.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { component in
            guard let first = component.first, Self.isIdentifierStart(first) else { return false }
            return component.allSatisfy { Self.isIdentifierStart($0) || Self.isDigit($0) }
        }
    }

    private static func isIdentifierStart(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "_" || (0x41...0x5A).contains(scalar.value) || (0x61...0x7A).contains(scalar.value)
    }

    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool {
        (0x30...0x39).contains(scalar.value)
    }
}

/// How a `date` argument is written on the command line, chosen with `format` in the extension
/// file. All of them are in UTC.
enum DateFormat: String, CaseIterable {
    /// `1970-01-01T00:00:00Z`
    case iso8601
    /// `1970-01-01`
    case date
    /// Whole seconds since 1970, such as `0`.
    case unix

    /// Resolves the extension file's `format`. A `date` argument defaults to `iso8601`, and any
    /// other type has no format.
    init?(resolving name: String?, for type: ArgumentValueType, command: String, path: String) throws {
        guard type == .date else {
            if name != nil {
                throw GeneratorError.formatRequiresADate(command: command, path: path)
            }
            return nil
        }
        guard let name else {
            self = .iso8601
            return
        }
        guard let format = DateFormat(rawValue: name) else {
            throw GeneratorError.unknownDateFormat(command: command, path: path, format: name)
        }
        self = format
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
