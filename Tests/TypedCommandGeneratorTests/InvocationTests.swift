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

private func fixtures() -> URL {
    fixturesDirectory()
}

@Suite("Generator invocation")
struct InvocationTests {
    @Test func parsesOptionsAndInputs() throws {
        let invocation = try GeneratorInvocation.parse([
            "--output-file", "out.swift",
            "--namespace", "Tools",
            "--access", "package",
            "--no-namespace-declaration",
            "a.json", "b.json",
        ])
        #expect(invocation.outputFile == "out.swift")
        #expect(invocation.options == GeneratorOptions(namespace: "Tools", access: .package, declareNamespace: false))
        #expect(invocation.inputs == ["a.json", "b.json"])
    }

    @Test func appliesDefaults() throws {
        let invocation = try GeneratorInvocation.parse(["--output-file", "out.swift", "a.json"])
        #expect(invocation.options == GeneratorOptions())
    }

    @Test func rejectsUnknownOptions() {
        #expect(throws: InvocationError.unknownOption("--bogus")) {
            try GeneratorInvocation.parse(["--bogus"])
        }
    }

    @Test func rejectsMissingValues() {
        #expect(throws: InvocationError.missingValue(option: "--output-file")) {
            try GeneratorInvocation.parse(["--output-file"])
        }
    }

    @Test func rejectsInvalidAccessLevels() {
        #expect(throws: InvocationError.invalidAccessLevel("private")) {
            try GeneratorInvocation.parse(["--output-file", "o", "--access", "private", "a.json"])
        }
    }

    @Test func requiresAnOutputFile() {
        #expect(throws: InvocationError.missingOutputFile) {
            try GeneratorInvocation.parse(["a.json"])
        }
    }

    @Test func requiresInputFiles() {
        #expect(throws: InvocationError.noInputFiles) {
            try GeneratorInvocation.parse(["--output-file", "o"])
        }
    }

    @Test func runWritesTheGeneratedSource() throws {
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).swift")
        defer { try? FileManager.default.removeItem(at: output) }

        let lipo = fixtures().appendingPathComponent("lipo.json")
        let lipoExtensions = fixtures().appendingPathComponent("lipo-ext.json")

        // The -ext.json is passed too, and must be ignored as an input.
        let options = GeneratorOptions(declareNamespace: false)
        try GeneratorInvocation(
            outputFile: output.path,
            options: options,
            inputs: [lipo.path, lipoExtensions.path]
        ).run()

        let expected = try generateTypedCommands(
            for: [
                ToolDefinition(
                    info: ToolInfo.decode(from: Data(contentsOf: lipo)),
                    extensions: CommandExtensions.decode(from: Data(contentsOf: lipoExtensions))
                )
            ],
            options: options
        )
        #expect(try String(contentsOf: output, encoding: .utf8) == expected)
    }

    @Test func runRejectsNonJSONInputs() {
        #expect(throws: InvocationError.notAJSONFile("tool.txt")) {
            try GeneratorInvocation(outputFile: "unused.swift", inputs: ["tool.txt"]).run()
        }
    }

    @Test func runReportsInvalidInputsWithThePath() throws {
        let broken = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        try Data("{}".utf8).write(to: broken)
        defer { try? FileManager.default.removeItem(at: broken) }

        do {
            try GeneratorInvocation(outputFile: "unused.swift", inputs: [broken.path]).run()
            Issue.record("Expected an invalid-input error")
        } catch let error as InvocationError {
            guard case .invalid(let path, _) = error else {
                Issue.record("Unexpected error \(error)")
                return
            }
            #expect(path == broken.path)
        }
    }
}
