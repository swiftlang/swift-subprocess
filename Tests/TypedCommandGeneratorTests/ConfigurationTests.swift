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

private func fixture(_ name: String) -> URL {
    fixturesDirectory().appendingPathComponent(name)
}

/// A scratch directory laid out like a target: `Commands/` holds lipo and tar,
/// `git.json` sits at the root, and a configuration file is written next to it.
private struct Workspace {
    let directory: URL
    let output: URL
    let config: URL

    init(configuration: String) throws {
        let fileManager = FileManager.default
        self.directory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let commands = self.directory.appendingPathComponent("Commands")
        try fileManager.createDirectory(at: commands, withIntermediateDirectories: true)

        for name in ["lipo.json", "lipo-ext.json", "tar.json"] {
            try fileManager.copyItem(at: fixture(name), to: commands.appendingPathComponent(name))
        }
        try fileManager.copyItem(at: fixture("git.json"), to: self.directory.appendingPathComponent("git.json"))

        self.config = self.directory.appendingPathComponent("subprocess-commands.json")
        try Data(configuration.utf8).write(to: self.config)
        self.output = self.directory.appendingPathComponent("out.swift")
    }

    /// Everything a plugin would pass: every JSON file, including the configuration.
    var candidates: [String] {
        [
            "Commands/lipo.json", "Commands/lipo-ext.json", "Commands/tar.json",
            "git.json", "subprocess-commands.json",
        ].map { self.directory.appendingPathComponent($0).path }
    }

    func invocation(extra: [String] = []) throws -> GeneratorInvocation {
        try GeneratorInvocation.parse(
            ["--output-file", self.output.path, "--config", self.config.path] + extra + self.candidates
        )
    }

    func generated() throws -> String {
        try String(contentsOf: self.output, encoding: .utf8)
    }

    func remove() {
        try? FileManager.default.removeItem(at: self.directory)
    }
}

@Suite("Glob")
struct GlobTests {
    @Test func starStaysWithinOneComponent() {
        #expect(Glob.matches(pattern: "*.json", path: "a.json"))
        #expect(!Glob.matches(pattern: "*.json", path: "dir/a.json"))
        #expect(Glob.matches(pattern: "Commands/*.json", path: "Commands/lipo.json"))
        #expect(!Glob.matches(pattern: "Commands/*.json", path: "Commands/sub/lipo.json"))
    }

    @Test func doubleStarMatchesAnyDepthIncludingNone() {
        #expect(Glob.matches(pattern: "**/*.json", path: "a.json"))
        #expect(Glob.matches(pattern: "**/*.json", path: "a/b/c.json"))
        #expect(Glob.matches(pattern: "Commands/**", path: "Commands/a/b.json"))
        #expect(!Glob.matches(pattern: "**/*.json", path: "a/b/c.txt"))
    }

    @Test func questionMarkMatchesOneCharacter() {
        #expect(Glob.matches(pattern: "tool?.json", path: "tool1.json"))
        #expect(!Glob.matches(pattern: "tool?.json", path: "tool.json"))
        #expect(!Glob.matches(pattern: "tool?.json", path: "tool12.json"))
    }

    @Test func starCanMatchTheEmptyString() {
        #expect(Glob.matches(pattern: "git*.json", path: "git.json"))
        #expect(Glob.matches(pattern: "*-ext.json", path: "tar-ext.json"))
    }
}

@Suite("Generator configuration")
struct GeneratorConfigurationTests {
    @Test func decodesWithDefaults() throws {
        let configuration = try GeneratorConfiguration.decode(from: Data("{}".utf8))
        #expect(configuration == GeneratorConfiguration())
        #expect(configuration.includes("a.json"))
        #expect(configuration.includes("deep/er/a.json"))
    }

    @Test func excludeBeatsInclude() throws {
        let configuration = GeneratorConfiguration(include: ["Commands/*.json"], exclude: ["Commands/tar.json"])
        #expect(configuration.includes("Commands/lipo.json"))
        #expect(!configuration.includes("Commands/tar.json"))
        #expect(!configuration.includes("other/lipo.json"))
    }

    @Test func theConfigurationFileIsNeverATool() {
        let configuration = GeneratorConfiguration()
        #expect(!configuration.includes("subprocess-commands.json"))
        #expect(!configuration.includes("Commands/subprocess-commands.json"))
    }

    @Test func invocationAppliesTheConfiguration() throws {
        let workspace = try Workspace(
            configuration: #"""
                {"namespace": "Tools", "access": "package",
                 "include": ["Commands/*.json"], "exclude": ["Commands/tar.json"]}
                """#
        )
        defer { workspace.remove() }

        try workspace.invocation().run()
        let source = try workspace.generated()

        #expect(source.contains("package struct LipoCommand"))
        #expect(source.contains("package enum Tools {}"))
        #expect(!source.contains("TarCommand"))
        #expect(!source.contains("GitCommand"))
    }

    @Test func commandLineOptionsOverrideTheConfiguration() throws {
        let workspace = try Workspace(
            configuration: #"{"namespace": "Tools", "access": "package", "include": ["Commands/lipo.json"]}"#
        )
        defer { workspace.remove() }

        try workspace.invocation(extra: ["--namespace", "Override", "--access", "public"]).run()
        let source = try workspace.generated()

        #expect(source.contains("public enum Override {}"))
        #expect(!source.contains("Tools"))
    }

    @Test func filteringOutEverythingStillWritesTheOutput() throws {
        let workspace = try Workspace(configuration: #"{"include": ["nothing/*.json"]}"#)
        defer { workspace.remove() }

        try workspace.invocation().run()
        let source = try workspace.generated()

        #expect(source.contains("public enum Commands {}"))
        #expect(!source.contains("struct "))
    }

    @Test func invalidConfigurationReportsItsPath() throws {
        let workspace = try Workspace(configuration: "{ not json")
        defer { workspace.remove() }

        do {
            _ = try workspace.invocation()
            Issue.record("Expected an invalid-configuration error")
        } catch let error as InvocationError {
            guard case .invalid(let path, _) = error else {
                Issue.record("Unexpected error \(error)")
                return
            }
            #expect(path == workspace.config.path)
        }
    }

    @Test func invalidAccessLevelInTheConfigurationIsRejected() throws {
        let workspace = try Workspace(configuration: #"{"access": "private"}"#)
        defer { workspace.remove() }

        #expect(throws: InvocationError.invalidAccessLevel("private")) {
            try workspace.invocation()
        }
    }
}
