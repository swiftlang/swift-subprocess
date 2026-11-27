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

/// A failure reports the command and the names of its options, never their values or the
/// positional arguments, because those are where secrets live.
@Suite("What a generated command reports about itself")
struct InvocationSummaryTests {
    @Test func theSummaryNamesTheSubcommandAndTheOptionsButNoValues() {
        let command = Commands.tar(.directory(FilePath("/secret/dir")))
            .create(
                .archive(FilePath("/secret/out.tar")),
                .compressed,
                .verbose,
                files: [FilePath("/secret/notes.txt")]
            )

        #expect(command.invocationSummary.contains("tar"))
        #expect(command.invocationSummary.hasSuffix(" -C --create --file -z -v"))
        #expect(!command.invocationSummary.contains("secret"))
        #expect(!command.invocationSummary.contains("notes.txt"))
    }

    @Test func anEqualsStyleOptionShowsTheBareTokenNotTheValue() {
        let command = Commands.spellings(.output("secret.txt"))

        #expect(command.invocationSummary.hasSuffix(" --output"))
        #expect(!command.invocationSummary.contains("secret"))
        #expect(!command.invocationSummary.contains("="))
    }

    @Test func aJoinedStyleOptionShowsTheBareTokenNotTheValue() {
        let command = Commands.spellings(.includeDir("/secret/include"))

        #expect(command.invocationSummary.hasSuffix(" -I"))
        #expect(!command.invocationSummary.contains("secret"))
    }

    @Test func aPositionalArgumentNeverAppears() {
        let command = Commands.spellings(.jobs(4), count: 12345)

        #expect(command.invocationSummary.hasSuffix(" -j"))
        #expect(!command.invocationSummary.contains("12345"))
    }

    @Test func aSubcommandWithNoOptionsSummarizesAsItsPath() {
        let command = Commands.tar().extract()

        #expect(command.invocationSummary.hasSuffix(" --extract"))
    }

    @Test func theSummaryIsIndependentOfTheArgumentVector() {
        let command = Commands.tar().create(.archive(FilePath("/secret/out.tar")), files: [FilePath("/secret/a")])

        #expect(command.configuration().arguments.description.contains("secret"))
        #expect(!command.invocationSummary.contains("secret"))
    }

    #if os(macOS)
    @Test func aFailureDescribesTheCommandWithoutItsValues() async {
        let command = Commands.tar().create(
            .archive(FilePath("/dev/null")),
            files: [FilePath("/no-such-secret/file")]
        )

        do {
            _ = try await command.run(output: .discarded)
            Issue.record("Expected a CommandError")
        } catch let error as CommandError {
            #expect(error.summary == command.invocationSummary)
            #expect(error.description.contains("--create --file"))
            #expect(!error.description.contains("no-such-secret"))
            #expect(!error.description.contains("/dev/null"))
        } catch {
            Issue.record("Expected a CommandError, got \(error)")
        }
    }
    #endif
}
