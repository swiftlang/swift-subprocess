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

@Suite("Generated commands for real tools")
struct RealToolTests {
    @Test func tarCreateKeepsParentOptionsSubcommandAndOrder() {
        let command = Commands.tar(.directory("/tmp/work"))
            .create(.archive("out.tar"), .compressed, .verbose, files: ["a", "b"])
        #expect(
            command.configuration().arguments
                == ["-C", platformPath("/tmp/work"), "--create", "--file", "out.tar", "-z", "-v", "a", "b"]
        )
    }

    @Test func tarExtract() {
        let command = Commands.tar().extract(.archive("in.tar"), .verbose)
        #expect(command.configuration().arguments == ["--extract", "--file", "in.tar", "-v"])
    }

    @Test func tarUsesTheTarExecutableByDefault() {
        #expect(Commands.tar().configuration().executable == .name("tar"))
    }

    @Test func getentPositionals() {
        let command = Commands.getent(database: "passwd", key: ["root", "nobody"])
        #expect(command.configuration().arguments == ["passwd", "root", "nobody"])
    }

    @Test func gitCommitKeepsParentOptionsAndSubcommandOptions() {
        let command = Commands.git(.workingDir("/repo")).commit(.allowEmpty, .message("initial"))
        #expect(
            command.configuration().arguments
                == ["-C", platformPath("/repo"), "commit", "--allow-empty", "--message", "initial"]
        )
    }

    @Test func gitInitIsASubcommandNamedLikeAKeyword() {
        let command = Commands.git().`init`()
        #expect(command.configuration().arguments == ["init"])
    }

    @Test func aCustomExecutableOverridesTheDefault() {
        let command = Commands.getent(executable: .path("/usr/bin/getent"), database: "group", key: ["wheel"])
        #expect(command.configuration().executable == .path("/usr/bin/getent"))
    }
}
