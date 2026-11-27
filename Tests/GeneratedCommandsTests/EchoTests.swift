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
import Testing

/// `Stress/echo.json` is generated and compiled by the plugin on every build. These tests
/// show that a generated command is a real, runnable command: the same value that a test
/// asserts on without launching anything also drives the program.
@Suite("A generated command, run for real", .serialized)
struct EchoTests {
    @Test func theArgumentVectorIsWhatTheToolAccepts() {
        let command = Commands.echo(.noNewline, text: ["hello", "world"])
        #expect(command.configuration().arguments == ["-n", "hello", "world"])
    }

    #if !os(Windows)
    @Test func aGeneratedCommandRunsTheProgramItDescribes() async throws {
        let output = try await Commands.echo(.noNewline, text: ["hello", "world"]).output(limit: 1024)
        #expect(output == "hello world")
    }

    @Test func withoutTheFlagTheProgramAddsANewline() async throws {
        let output = try await Commands.echo(text: ["hello"]).output(limit: 1024)
        #expect(output == "hello\n")
    }
    #endif
}
