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
import Testing
import TypedCommandGenerator

@Suite("Command line")
struct CommandLineTests {
    @Test(arguments: ["--help", "-h"])
    func helpPrintsTheUsageAndSucceeds(flag: String) {
        #expect(
            GeneratorInvocation.execute([flag]) == CommandLineResult(standardOutput: GeneratorInvocation.usage + "\n")
        )
    }

    @Test func helpIsRecognizedBesideOtherOptions() {
        let result = GeneratorInvocation.execute(["--namespace", "Tools", "--help"])
        #expect(result.status == 0)
        #expect(result.standardOutput == GeneratorInvocation.usage + "\n")
    }

    @Test func aValueThatLooksLikeHelpIsAValue() {
        let result = GeneratorInvocation.execute(["--output-file", "--help"])
        #expect(result.status == 1)
        #expect(result.standardOutput.isEmpty)
        #expect(result.standardError.contains("No input files"))
    }

    @Test func theUsageMentionsTheShortHelpFlagAndTheTerminator() {
        #expect(GeneratorInvocation.usage.contains("-h, --help"))
        #expect(GeneratorInvocation.usage.contains("Treat every remaining argument as an input file."))
    }

    @Test func doubleDashEndsTheOptions() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), "--", "-weird.json"])

        #expect(result.status == 1)
        #expect(result.standardError.contains("-weird.json"))
        #expect(result.standardError.contains("Unable to read"))
        #expect(!result.standardError.contains("Unknown option"))
    }

    @Test func anUnknownOptionIsReportedWithThePrefixAndStatusOne() {
        #expect(
            GeneratorInvocation.execute(["--bogus"])
                == CommandLineResult(standardError: "generate-typed-commands: Unknown option --bogus.\nTry 'generate-typed-commands --help'.\n", status: 1)
        )
    }

    @Test func onlyUsageErrorsSuggestHelp() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }

        let usage = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift")])
        #expect(usage.standardError.contains("Try 'generate-typed-commands --help'."))

        let file = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), scratch.path("missing.json")])
        #expect(!file.standardError.contains("--help"))
    }

    @Test func everyOptionThatTakesAValueIsConsumedByTheParser() {
        #expect(!GeneratorInvocation.optionsWithValues.isEmpty)
        for option in GeneratorInvocation.optionsWithValues {
            #expect(throws: InvocationError.missingValue(option: option)) {
                _ = try GeneratorInvocation.parse([option])
            }
        }
    }

    @Test func aSuccessfulRunIsSilentAndWritesTheOutput() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), scratch.path("tool.json")])

        #expect(result == CommandLineResult())
        #expect(scratch.exists("out.swift"))
    }

    @Test func aConfigurationThatSelectsNothingWarnsButStillWritesTheOutput() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))
        try scratch.write("subprocess-commands.json", #"{"exclude": ["**/*.json"]}"#)

        let result = GeneratorInvocation.execute([
            "--output-file", scratch.path("out.swift"),
            "--config", scratch.path("subprocess-commands.json"),
            scratch.path("tool.json"),
        ])

        #expect(result.status == 0)
        #expect(result.standardError.hasPrefix("generate-typed-commands: warning:"))
        #expect(result.standardError.contains("select none of the 1 input file(s)"))
        #expect(scratch.exists("out.swift"))
    }

    @Test func onlyExtensionFilesWarn() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool-ext.json", "{}")

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), scratch.path("tool-ext.json")])

        #expect(result.status == 0)
        #expect(result.standardError.contains("only -ext.json files"))
    }

    @Test func aMissingInputIsReportedInPlainWords() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), scratch.path("missing.json")])

        #expect(result.status == 1)
        #expect(result.standardError.contains("Unable to read"))
        #expect(result.standardError.contains("missing.json"))
        #expect(!result.standardError.contains("Error Domain"))
        #expect(!result.standardError.contains("NSCocoaErrorDomain"))
    }

    @Test func anOutputThatCannotBeWrittenIsReportedAsAWriteFailure() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("nope/out.swift"), scratch.path("tool.json")])

        #expect(result.status == 1)
        #expect(result.standardError.contains("Unable to write"))
        #expect(result.standardError.contains("nope/out.swift"))
    }

    @Test func aDecodingErrorSaysWhatIsWrongAndWhere() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))
        try scratch.write("tool-ext.json", #"{"runnable": 5}"#)

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), scratch.path("tool.json")])

        #expect(result.status == 1)
        #expect(result.standardError.contains("tool-ext.json is not valid"))
        #expect(result.standardError.contains("runnable"))
        #expect(!result.standardError.contains("CodingKeys"))
    }

    @Test func anInvalidConfigurationNamesTheKey() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("tool.json", toolDescription("tool"))
        try scratch.write("subprocess-commands.json", #"{"include": 5}"#)

        let result = GeneratorInvocation.execute([
            "--output-file", scratch.path("out.swift"),
            "--config", scratch.path("subprocess-commands.json"),
            scratch.path("tool.json"),
        ])

        #expect(result.status == 1)
        #expect(result.standardError.contains("is not valid"))
        #expect(result.standardError.contains("include"))
    }

    @Test func everyInvocationErrorSaysWhatIsWrong() {
        let cases: [(InvocationError, String)] = [
            (.missingValue(option: "--config"), "--config"),
            (.unknownOption("--x"), "--x"),
            (.invalidAccessLevel("private"), "'private'"),
            (.missingOutputFile, "--output-file"),
            (.noInputFiles, "No input files"),
            (.notAJSONFile("a.txt"), "a.txt is not a .json file"),
            (.unreadable(path: "a.json", reason: "gone"), "Unable to read a.json: gone"),
            (.unwritable(path: "o.swift", reason: "denied"), "Unable to write o.swift: denied"),
            (.invalid(path: "a.json", reason: "bad"), "a.json is not valid: bad"),
            (.compositionCycle(path: "a.json"), "a.json is part of a cycle"),
            (.selectionInChildExtension(path: "c.json"), "put the selection"),
            (
                .invalidSubcommandFile(extensionFile: "d-ext.json", subcommand: "build", file: "b"),
                "d-ext.json names 'b' as the file of subcommand 'build'"
            ),
            (
                .subcommandFile(
                    extensionFile: "d-ext.json",
                    subcommand: "build",
                    file: "b.json",
                    reason: "it can't be read: gone"
                ),
                "d-ext.json names 'b.json' for subcommand 'build', but it can't be read: gone"
            ),
        ]
        for (error, expected) in cases {
            #expect(String(describing: error).contains(expected), "\(error)")
        }
    }

    @Test func everyGeneratorErrorSaysWhatIsWrong() {
        let cases: [(GeneratorError, String)] = [
            (.argumentHasNoName(command: "git commit"), "git commit"),
            (.optionHasNoSpelling(command: "git", argument: "x"), "'x'"),
            (.unknownArgumentType(command: "git", path: "p", type: "blob"), "'blob'"),
            (.unknownOptionStyle(command: "git", path: "p", style: "wild"), "'wild'"),
            (.styleRequiresAnOption(command: "git", path: "p"), "can't have a style"),
            (.unknownCommand(tool: "git", path: "comit"), "'comit'"),
            (.invalidNamespace(namespace: "My Tools", reason: "no"), "'My Tools'"),
            (.nameCollision(command: "git", name: "x", first: "a", second: "b"), "twice"),
        ]
        for (error, expected) in cases {
            #expect(String(describing: error).contains(expected), "\(error)")
        }
    }
}
