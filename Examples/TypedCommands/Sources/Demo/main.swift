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

import Subprocess
import SubprocessCommands

// `Commands` and `EchoCommand` are generated from Commands/echo.json at build time.
let command = Commands.echo(.noNewline, text: ["hello", "typed", "commands"])

// The command line is plain data, so it can be checked without running anything.
print("arguments:", command.configuration().arguments)

let output = try await command.output(limit: 1024)
print("output:", output ?? "<not text>")
