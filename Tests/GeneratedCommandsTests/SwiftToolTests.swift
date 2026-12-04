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

/// These commands are not checked in. The GenerateTypedCommands plugin generates
/// them from `Stress/swift.json` on every build, so compiling this target also
/// compiles the generated source for a large ArgumentParser description.
@Suite("Generated swift commands, built by the plugin")
struct SwiftToolTests {
    @Test func buildAddsOnlyItsSubcommandName() {
        #expect(Commands.swift().build().configuration().arguments == ["build"])
    }

    @Test func nestedSubcommandsAppendEachLevel() {
        #expect(Commands.swift().package().reset().configuration().arguments == ["package", "reset"])
        #expect(Commands.swift().package().clean().configuration().arguments == ["package", "clean"])
    }

    @Test func aKeywordNamedSubcommandWorksTwoLevelsDown() {
        #expect(Commands.swift().package().`init`().configuration().arguments == ["package", "init"])
    }

    @Test func requiredPositionalsFollowTheSubcommand() {
        let bundle = "https://example.com/sdk.artifactbundle.tar.gz"
        let install = Commands.swift().sdk().install(bundlePathOrUrl: bundle)
        #expect(install.configuration().arguments == ["sdk", "install", bundle])

        let remove = Commands.swift().sdk().remove(sdkIdOrBundleName: "my-sdk")
        #expect(remove.configuration().arguments == ["sdk", "remove", "my-sdk"])
    }

    @Test func optionsKeepTheirLongSpellingAndOrder() {
        let build = Commands.swift().build(.scratchPath("/tmp/scratch"), .packagePath("/work/pkg"))
        #expect(
            build.configuration().arguments
                == ["build", "--scratch-path", "/tmp/scratch", "--package-path", platformPath("/work/pkg")]
        )
    }

    @Test func aRepeatedOptionIsGivenOnceForEachValue() {
        let build = Commands.swift().build(.toolset("a.json"), .toolset("b.json"))
        #expect(build.configuration().arguments == ["build", "--toolset", "a.json", "--toolset", "b.json"])
    }

    @Test func theExecutableFlowsDownTheChain() {
        let reset = Commands.swift(executable: .path("/usr/bin/swift")).package().reset()
        #expect(reset.configuration().executable == .path("/usr/bin/swift"))
        #expect(Commands.swift().package().reset().configuration().executable == .name("swift"))
    }
}
