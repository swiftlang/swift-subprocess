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

/// Matches `/`-separated relative paths against simple glob patterns.
///
/// `*` matches any run of characters within one path component, `?` matches
/// one character within a component, and a `**` component matches zero or
/// more whole components. Patterns and paths are relative, and `.` components are ignored,
/// so `./Commands/*.json` is the same as `Commands/*.json`. Brackets and braces have no
/// special meaning, and matching is case-sensitive.
package enum Glob {
    package static func matches(pattern: String, path: String) -> Bool {
        let patternComponents = pattern.split(separator: "/").filter { $0 != "." }.map(String.init)
        let pathComponents = path.split(separator: "/").filter { $0 != "." }.map(String.init)
        return self.matchComponents(patternComponents[...], pathComponents[...])
    }

    private static func matchComponents(_ pattern: ArraySlice<String>, _ path: ArraySlice<String>) -> Bool {
        guard let first = pattern.first else { return path.isEmpty }

        if first == "**" {
            var remaining = path
            while true {
                if self.matchComponents(pattern.dropFirst(), remaining) { return true }
                if remaining.isEmpty { return false }
                remaining = remaining.dropFirst()
            }
        }

        guard let component = path.first, self.matchComponent(Array(first)[...], Array(component)[...]) else {
            return false
        }
        return self.matchComponents(pattern.dropFirst(), path.dropFirst())
    }

    private static func matchComponent(_ pattern: ArraySlice<Character>, _ text: ArraySlice<Character>) -> Bool {
        guard let first = pattern.first else { return text.isEmpty }

        if first == "*" {
            var remaining = text
            while true {
                if self.matchComponent(pattern.dropFirst(), remaining) { return true }
                if remaining.isEmpty { return false }
                remaining = remaining.dropFirst()
            }
        }

        guard let character = text.first else { return false }
        if first == "?" || first == character {
            return self.matchComponent(pattern.dropFirst(), text.dropFirst())
        }
        return false
    }
}
