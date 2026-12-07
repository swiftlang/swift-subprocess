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

enum Naming {
    static let keywords: Set<String> = [
        "associatedtype", "class", "deinit", "enum", "extension", "fileprivate", "func", "import", "init", "inout",
        "internal", "let", "open", "operator", "private", "precedencegroup", "protocol", "public", "rethrows",
        "static", "struct", "subscript", "typealias", "var", "break", "case", "catch", "continue", "default",
        "defer", "do", "else", "fallthrough", "for", "guard", "if", "in", "repeat", "return", "throw", "switch",
        "where", "while", "Any", "as", "await", "false", "is", "nil", "self", "Self", "super", "throws", "true",
        "try", "Type", "Protocol",
    ]

    /// Splits a command or argument name such as `diff-index` or `input_file`
    /// into its alphanumeric words.
    static func words(_ name: String) -> [Substring] {
        name.split(whereSeparator: { !($0.isLetter || $0.isNumber) })
    }

    private static func capitalizingFirst(_ word: Substring) -> String {
        String(word.prefix(1)).uppercased() + String(word.dropFirst())
    }

    private static func sanitized(_ identifier: String) -> String {
        guard let first = identifier.first else { return "_" }
        return first.isNumber ? "_" + identifier : identifier
    }

    /// `diff-index` becomes `DiffIndex`.
    static func upperCamel(_ name: String) -> String {
        sanitized(self.words(name).map(self.capitalizingFirst).joined())
    }

    /// `diff-index` becomes `diffIndex`, and `input_file` becomes `inputFile`.
    static func lowerCamel(_ name: String) -> String {
        let parts = self.words(name)
        guard let first = parts.first else { return "_" }
        let allCapitals = first.allSatisfy { !$0.isLowercase }
        let head = allCapitals ? first.lowercased() : String(first.prefix(1)).lowercased() + String(first.dropFirst())
        let tail = parts.dropFirst().map(self.capitalizingFirst).joined()
        return sanitized(head + tail)
    }

    /// Wraps Swift keywords in backticks so they can be used as identifiers.
    static func identifier(_ name: String) -> String {
        self.keywords.contains(name) ? "`\(name)`" : name
    }

    static func typeName(forCommand name: String) -> String {
        self.upperCamel(name) + "Command"
    }
}
