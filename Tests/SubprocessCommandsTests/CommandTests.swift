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
import Subprocess
import SubprocessCommands
import Testing

#if canImport(System)
import System
#else
import SystemPackage
#endif

/// Reads a program's whole standard output from the sequence a streaming `body` receives.
private func collect(_ sequence: SubprocessOutputSequence) async throws -> String {
    var collected = ""
    for try await buffer in sequence {
        collected += buffer.withUnsafeBytes { String(decoding: $0, as: UTF8.self) }
    }
    return collected
}

private func makeScratchDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

struct Echo: OutputCommand {
    var words: [String]

    func configuration() -> Configuration {
        Configuration(executable: .name("echo"), arguments: Arguments(self.words))
    }
}

struct Lines: OutputCommand {
    func configuration() -> Configuration {
        Configuration(
            executable: .name("sh"),
            arguments: ["-c", "printf 'one\\ntwo\\nthree\\n'"]
        )
    }
}

struct FailsAfterOutput: OutputCommand {
    func configuration() -> Configuration {
        Configuration(
            executable: .name("sh"),
            arguments: ["-c", "echo partial; exit 3"]
        )
    }
}

/// Echoes its standard input.
struct ReadsInput: OutputCommand {
    func configuration() -> Configuration {
        Configuration(executable: .name("cat"))
    }
}

/// A program that doesn't exist, so launching it fails.
struct Missing: OutputCommand {
    func configuration() -> Configuration {
        Configuration(executable: .name("typed-commands-no-such-program"))
    }
}

/// Writes to standard error, then fails.
struct FailsWithMessage: Command {
    func configuration() -> Configuration {
        Configuration(
            executable: .name("sh"),
            arguments: ["-c", "echo oops >&2; exit 2"]
        )
    }
}

struct BodyError: Error {}

struct Succeeding: Command {
    func configuration() -> Configuration {
        Configuration(executable: .name("true"))
    }
}

struct Failing: Command {
    func configuration() -> Configuration {
        Configuration(executable: .name("false"))
    }
}

struct PrintVariable: OutputCommand {
    func configuration() -> Configuration {
        Configuration(
            executable: .name("sh"),
            arguments: ["-c", "printf %s \"$TYPED_COMMAND\""],
            environment: .inherit.updating(["TYPED_COMMAND": "from-command"])
        )
    }
}

/// Creates a file in its working directory, which the command may or may not choose itself.
struct TouchMarker: Command {
    var workingDirectory: FilePath?

    func configuration() -> Configuration {
        Configuration(
            executable: .name("sh"),
            arguments: ["-c", "touch marker.txt"],
            workingDirectory: self.workingDirectory
        )
    }
}

@Suite("SubprocessCommands", .serialized)
struct CommandTests {
    @Test func configurationIsPureAndTestable() {
        let configuration = Echo(words: ["a", "b"]).configuration()
        #expect(configuration.arguments == ["a", "b"])
    }

    @Test func anOverrideReplacesTheCommandsOwnValueAndNilLeavesItAlone() {
        let command = TouchMarker(workingDirectory: "/original")

        let unchanged = command.applyingOverrides(environment: nil, workingDirectory: nil, platformOptions: nil)
        #expect(unchanged.workingDirectory == "/original")

        let overridden = command.applyingOverrides(environment: nil, workingDirectory: "/override", platformOptions: nil)
        #expect(overridden.workingDirectory == "/override")
    }

    @Test func aPlatformOptionsOverrideReplacesTheCommandsOwn() {
        var options = PlatformOptions()
        options.teardownSequence = [.gracefulShutDown(allowedDurationToNextStep: .seconds(1))]
        let command = TouchMarker()

        let unchanged = command.applyingOverrides(environment: nil, workingDirectory: nil, platformOptions: nil)
        #expect(unchanged.platformOptions.teardownSequence.isEmpty)

        let overridden = command.applyingOverrides(environment: nil, workingDirectory: nil, platformOptions: options)
        #expect(overridden.platformOptions.teardownSequence.count == 1)
    }

    #if !os(Windows)
    @Test func outputCollectsStandardOutput() async throws {
        let output = try await Echo(words: ["hello"]).output(limit: 1024)
        #expect(output == "hello\n")
    }

    @Test func standardErrorCanBeRedirectedToTheCallersStandardError() async throws {
        let output = try await Echo(words: ["hi"]).output(limit: 1024, error: .currentStandardError)
        #expect(output == "hi\n")
    }

    @Test func standardErrorIsReturnedWhenRequested() async throws {
        let result = try await FailsWithMessage().run(
            output: .discarded,
            error: .string(limit: 64),
            throwOnFailure: false
        )
        #expect(result.standardError == "oops\n")
        #expect(!result.terminationStatus.isSuccess)
    }

    @Test func aSuccessfulRunReturnsTheResult() async throws {
        let result = try await Succeeding().run(output: .discarded)
        #expect(result.terminationStatus.isSuccess)
    }

    @Test func unsuccessfulExitThrowsByDefault() async {
        await #expect(throws: CommandError.self) {
            _ = try await Failing().run(output: .discarded)
        }
    }

    @Test func throwOnFailureFalseReturnsStatus() async throws {
        let result = try await Failing().run(output: .discarded, throwOnFailure: false)
        #expect(!result.terminationStatus.isSuccess)
    }

    @Test func commandEnvironmentIsUsedByDefault() async throws {
        let output = try await PrintVariable().output(limit: 1024)
        #expect(output == "from-command")
    }

    @Test func callerEnvironmentOverridesCommandEnvironment() async throws {
        let output = try await PrintVariable().output(
            environment: .inherit.updating(["TYPED_COMMAND": "override"]),
            limit: 1024
        )
        #expect(output == "override")
    }

    @Test func aCallerWorkingDirectoryTakesEffect() async throws {
        let directory = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        _ = try await TouchMarker().run(workingDirectory: FilePath(directory.path), output: .discarded)

        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("marker.txt").path))
    }

    @Test func theCommandsOwnWorkingDirectoryIsUsedByDefault() async throws {
        let directory = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        _ = try await TouchMarker(workingDirectory: FilePath(directory.path)).run(output: .discarded)

        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("marker.txt").path))
    }

    @Test func streamingDeliversTheWholeOutput() async throws {
        let text = try await Lines().output { sequence in
            try await collect(sequence)
        }
        #expect(text == "one\ntwo\nthree\n")
    }

    @Test func streamingStillDeliversOutputWrittenBeforeAFailure() async throws {
        let text = try await FailsAfterOutput().output(throwOnFailure: false) { sequence in
            try await collect(sequence)
        }
        #expect(text == "partial\n")

        await #expect(throws: CommandError.self) {
            _ = try await FailsAfterOutput().output { sequence in
                try await collect(sequence)
            }
        }
    }

    @Test func aBodyErrorIsRethrown() async {
        await #expect(throws: BodyError.self) {
            let _: Int = try await Lines().output { _ in
                throw BodyError()
            }
        }
    }

    @Test func streamingUsesTheCallersEnvironment() async throws {
        let text = try await PrintVariable().output(
            environment: .inherit.updating(["TYPED_COMMAND": "streamed"])
        ) { sequence in
            try await collect(sequence)
        }
        #expect(text == "streamed")
    }

    @Test func aFailureCarriesTheConfigurationThatActuallyRan() async {
        let directory = FilePath(FileManager.default.temporaryDirectory.path)
        do {
            _ = try await Failing().run(workingDirectory: directory, output: .discarded)
            Issue.record("Expected a CommandError")
        } catch let error as CommandError {
            #expect(error.configuration.workingDirectory == directory)
            #expect(!error.terminationStatus.isSuccess)
        } catch {
            Issue.record("Expected a CommandError, got \(error)")
        }
    }

    @Test func inputIsPassedToTheProgram() async throws {
        let result = try await ReadsInput().run(input: .string("hello"), output: .string(limit: 64))
        #expect(result.standardOutput == "hello")
    }

    @Test func outputBeyondTheLimitThrows() async {
        await #expect(throws: SubprocessError.self) {
            _ = try await Echo(words: ["more than four bytes"]).output(limit: 4)
        }
    }

    @Test func aProgramThatCannotBeLaunchedThrowsASubprocessError() async {
        await #expect(throws: SubprocessError.self) {
            _ = try await Missing().output(limit: 16)
        }
        await #expect(throws: SubprocessError.self) {
            let _: Int = try await Missing().output { _ in 0 }
        }
    }

    @Test func aHandWrittenCommandSummarizesAsItsExecutableAlone() {
        let command = Echo(words: ["--token", "hunter2"])

        #expect(command.invocationSummary.contains("echo"))
        #expect(!command.invocationSummary.contains("--token"))
        #expect(!command.invocationSummary.contains("hunter2"))
    }

    @Test func aCommandErrorDescriptionNeverIncludesTheArguments() {
        let error = CommandError(
            terminationStatus: .exited(1),
            configuration: Echo(words: ["--token", "hunter2"]).configuration()
        )

        #expect(error.description.contains("echo"))
        #expect(error.description.contains("terminated unsuccessfully"))
        #expect(!error.description.contains("hunter2"))
        #expect(!error.description.contains("--token"))
        #expect(error.configuration.arguments.description.contains("hunter2"))
    }

    @Test func aCommandErrorCanCarryAnExplicitSummary() {
        let error = CommandError(
            terminationStatus: .exited(1),
            configuration: Echo(words: ["x"]).configuration(),
            summary: "tool build --verbose"
        )

        #expect(error.summary == "tool build --verbose")
        #expect(error.description.hasPrefix("tool build --verbose terminated unsuccessfully"))
    }

    @Test func theDescriptionOfAFailureNamesTheProgramAndTheStatusButNotTheArguments() async {
        do {
            _ = try await FailsAfterOutput().run(output: .discarded)
            Issue.record("Expected a CommandError")
        } catch let error as CommandError {
            let text = String(describing: error)
            #expect(text.contains("terminated unsuccessfully"))
            #expect(text.contains("sh"))
            #expect(!text.contains("echo partial"))
            #expect(!text.contains("-c"))
            #expect(text.contains("3"))
        } catch {
            Issue.record("Expected a CommandError, got \(error)")
        }
    }
    #endif
}
