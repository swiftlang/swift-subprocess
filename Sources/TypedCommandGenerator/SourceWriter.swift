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

/// Accumulates generated source with automatic indentation. Blank lines are
/// requested with `blank()` and only written when more content follows, so the
/// output never has a blank line after an opening brace or before a closing one.
struct SourceWriter {
    private(set) var text = ""
    private var level = 0
    private var pendingBlank = false
    private var justOpened = true

    mutating func line(_ content: String) {
        if self.pendingBlank && !self.justOpened {
            self.text += "\n"
        }
        self.pendingBlank = false
        self.justOpened = false
        self.text += String(repeating: "    ", count: self.level) + content + "\n"
    }

    mutating func blank() {
        self.pendingBlank = true
    }

    mutating func indent() {
        self.level += 1
        self.pendingBlank = false
        self.justOpened = true
    }

    mutating func dedent() {
        self.level -= 1
        self.pendingBlank = false
    }

    mutating func open(_ header: String) {
        self.line(header)
        self.indent()
    }

    mutating func close(_ footer: String = "}") {
        self.dedent()
        self.line(footer)
    }

    /// Writes `head`, one parameter per line, then `tail`; or `head + tail`
    /// on one line when there are no parameters.
    mutating func signature(head: String, parameters: [String], tail: String) {
        guard !parameters.isEmpty else {
            self.line(head + tail)
            return
        }
        self.line(head)
        self.indent()
        for (index, parameter) in parameters.enumerated() {
            self.line(parameter + (index < parameters.count - 1 ? "," : ""))
        }
        self.dedent()
        self.line(tail)
    }
}
