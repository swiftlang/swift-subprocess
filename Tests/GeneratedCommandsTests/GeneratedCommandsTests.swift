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

import Testing
import Subprocess
import SubprocessCommands
#if canImport(System)
import System
#else
import SystemPackage
#endif

@Suite("Generated commands")
struct GeneratedCommandsTests {
    @Test func positionalArgumentsBecomeArguments() {
        let command = Commands.lipo(inputFile: ["a", "b"])
        #expect(command.configuration().arguments == ["a", "b"])
    }

    @Test func subcommandsAppendTheirNameAndOptions() {
        let command = Commands.lipo(inputFile: ["a", "b"]).create(.output("out"))
        #expect(command.configuration().arguments == ["a", "b", "-create", "-output", "out"])
    }
}
