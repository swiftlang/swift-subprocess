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

#if canImport(System)
import System
#else
import SystemPackage
#endif

/// `Stress/spellings.json` is generated and compiled by the plugin on every
/// build, so these tests check the argument vectors of compiled generated code.
@Suite("Value types and option spellings, built by the plugin")
struct SpellingTests {
    @Test func typedValuesAreEmittedWithTheirDescription() {
        let command = Commands.spellings(.jobs(4), .ratio(0.5), .strict(true), count: 3)
        #expect(
            command.configuration().arguments
                == ["-j", "4", "--ratio", "0.5", "--strict", "true", "3"]
        )
    }

    @Test func theEqualsStyleJoinsTheValueToTheOptionWithAnEqualsSign() {
        let command = Commands.spellings(.output("out.txt"))
        #expect(command.configuration().arguments == ["--output=out.txt"])
    }

    @Test func theJoinedStyleAppendsTheValueDirectly() {
        let command = Commands.spellings(.includeDir("/usr/include"))
        #expect(command.configuration().arguments == ["-I" + platformPath("/usr/include")])
    }
}
