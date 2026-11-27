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

/// What running `generate-typed-commands` produces: the text for each standard
/// stream and the exit status.
package struct CommandLineResult: Sendable, Hashable {
    package var standardOutput: String
    package var standardError: String
    package var status: Int32

    package init(standardOutput: String = "", standardError: String = "", status: Int32 = 0) {
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.status = status
    }
}

extension GeneratorInvocation {
    /// The options that take a value. A test checks that `parse` consumes a value for each of them.
    package static let optionsWithValues: Set<String> = ["--output-file", "--config", "--namespace", "--access"]

    /// Runs `generate-typed-commands` with `arguments` and returns what it would print and exit with.
    ///
    /// The executable only prints the result, so everything it does can be tested here.
    package static func execute(_ arguments: [String]) -> CommandLineResult {
        if Self.requestsHelp(arguments) {
            return CommandLineResult(standardOutput: Self.usage + "\n")
        }
        do {
            let warnings = try Self.parse(arguments).run()
            return CommandLineResult(
                standardError: warnings.map { "generate-typed-commands: warning: \($0)\n" }.joined()
            )
        } catch {
            let hint =
                (error as? InvocationError)?.isUsageError == true ? "Try 'generate-typed-commands --help'.\n" : ""
            return CommandLineResult(
                standardError: "generate-typed-commands: \(Self.message(for: error))\n" + hint,
                status: 1
            )
        }
    }

    /// Whether `--help` or `-h` is given as an option, rather than as the value of another
    /// option or after `--`.
    private static func requestsHelp(_ arguments: [String]) -> Bool {
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            if argument == "--help" || argument == "-h" {
                return true
            }
            if argument == "--" {
                return false
            }
            if Self.optionsWithValues.contains(argument) {
                _ = iterator.next()
            }
        }
        return false
    }

    /// A description of an error for a person: the system's wording for file errors, and for
    /// a decoding error what is wrong and where, instead of the raw `DecodingError` dump.
    static func message(for error: any Error) -> String {
        if let decoding = error as? DecodingError {
            switch decoding {
            case .keyNotFound(let key, let context):
                return "missing the key '\(key.stringValue)'" + Self.location(of: context.codingPath)
            case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
                return context.debugDescription + Self.location(of: context.codingPath)
            @unknown default:
                return String(describing: decoding)
            }
        }
        if error is CocoaError || error is POSIXError {
            return error.localizedDescription
        }
        return String(describing: error)
    }

    private static func location(of path: [any CodingKey]) -> String {
        guard !path.isEmpty else { return "" }
        let text = path.map { key in key.intValue.map { "[\($0)]" } ?? key.stringValue }.joined(separator: ".")
        return " (at '\(text)')"
    }
}
