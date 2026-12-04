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

/// A scratch directory holding tool descriptions.
private struct Scratch {
    let url: URL

    init() throws {
        self.url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: self.url, withIntermediateDirectories: true)
    }

    func write(_ name: String, _ contents: String) throws {
        try Data(contents.utf8).write(to: self.url.appendingPathComponent(name))
    }

    func path(_ name: String) -> String {
        self.url.appendingPathComponent(name).path
    }

    func generate(_ inputs: [String], configuration: GeneratorConfiguration? = nil) throws -> String {
        let output = self.path("out.swift")
        try GeneratorInvocation(
            outputFile: output,
            inputs: inputs,
            configuration: configuration,
            configurationRoot: configuration == nil ? nil : self.url.standardizedFileURL.path
        ).run()
        return try String(contentsOfFile: output, encoding: .utf8)
    }

    func remove() {
        try? FileManager.default.removeItem(at: self.url)
    }
}

private func description(_ name: String) -> String {
    #"{"serializationVersion": 0, "command": {"commandName": "\#(name)"}}"#
}

private let driverExtension = #"{"subcommands": {"build": {"file": "driver-build.json"}}}"#

private func writeDriver(into scratch: Scratch) throws {
    try scratch.write("driver.json", description("driver"))
    try scratch.write("driver-ext.json", driverExtension)
    try scratch.write("driver-build.json", description("driver-build"))
}

@Suite("Input selection")
struct InputSelectionTests {
    @Test func excludingADriverReleasesItsSubcommandFiles() throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        try writeDriver(into: scratch)

        let source = try scratch.generate(
            ["driver.json", "driver-ext.json", "driver-build.json"].map(scratch.path),
            configuration: GeneratorConfiguration(exclude: ["driver.json"])
        )

        #expect(source.contains("struct DriverBuildCommand"))
        #expect(!source.contains("struct DriverCommand"))
    }

    @Test func aSelectedDriverStillComposesSubcommandFilesTheConfigurationExcludes() throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        try writeDriver(into: scratch)

        let source = try scratch.generate(
            ["driver.json", "driver-ext.json", "driver-build.json"].map(scratch.path),
            configuration: GeneratorConfiguration(exclude: ["driver-build.json"])
        )

        #expect(source.contains("struct DriverCommand"))
        #expect(source.contains("struct BuildCommand"))
        #expect(!source.contains("DriverBuildCommand"))
    }

    @Test func aSubcommandFileIsNotGeneratedOnItsOwn() throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        try writeDriver(into: scratch)

        let source = try scratch.generate(["driver.json", "driver-build.json"].map(scratch.path))

        #expect(source.contains("struct BuildCommand"))
        #expect(!source.contains("DriverBuildCommand"))
    }

    @Test func theSameFileNamedTwiceIsOneInput() throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        try scratch.write("solo.json", description("solo"))

        let source = try scratch.generate([
            scratch.path("solo.json"),
            scratch.url.path + "/./solo.json",
            scratch.path("solo.json"),
        ])

        #expect(source.components(separatedBy: "struct SoloCommand").count == 2)
    }

    @Test(arguments: ["driver-build", "driver-build.txt", "driver-build-ext.json"])
    func aSubcommandFileMustBeAToolDescription(file: String) throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        try scratch.write("driver.json", description("driver"))
        try scratch.write("driver-ext.json", #"{"subcommands": {"build": {"file": "\#(file)"}}}"#)

        #expect(
            throws: InvocationError.invalidSubcommandFile(
                extensionFile: scratch.path("driver-ext.json"),
                subcommand: "build",
                file: file
            )
        ) {
            _ = try scratch.generate([scratch.path("driver.json")])
        }
    }

    @Test func theSubcommandFileErrorNamesTheExtensionFileTheKeyAndTheFile() {
        let error = InvocationError.invalidSubcommandFile(
            extensionFile: "driver-ext.json",
            subcommand: "build",
            file: "driver-build"
        )
        let text = String(describing: error)
        #expect(text.contains("driver-ext.json"))
        #expect(text.contains("'build'"))
        #expect(text.contains("'driver-build'"))
    }
}
