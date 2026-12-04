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

/// A scratch directory that a test fills with tool descriptions.
struct ScratchDirectory {
    let url: URL

    init() throws {
        self.url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: self.url, withIntermediateDirectories: true)
    }

    func write(_ name: String, _ contents: String) throws {
        try Data(contents.utf8).write(to: self.url.appendingPathComponent(name))
    }

    func makeDirectory(_ name: String) throws {
        try FileManager.default.createDirectory(
            at: self.url.appendingPathComponent(name),
            withIntermediateDirectories: true
        )
    }

    func path(_ name: String) -> String {
        self.url.appendingPathComponent(name).path
    }

    func exists(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: self.path(name))
    }

    /// Generates the source for the tool descriptions at `inputs`, which are full paths, and returns it.
    func generate(_ inputs: [String]) throws -> String {
        let output = self.path("out.swift")
        try GeneratorInvocation(outputFile: output, inputs: inputs).run()
        return try String(contentsOfFile: output, encoding: .utf8)
    }

    func remove() {
        try? FileManager.default.removeItem(at: self.url)
    }
}

/// The directory of fixture descriptions that SwiftPM copies next to the tests.
///
/// Where a test runner doesn't provide the resource bundle, this records a clear failure and returns
/// a path that doesn't exist, so the tests that need the fixtures fail instead of the run crashing.
func fixturesDirectory() -> URL {
    guard let resources = Bundle.module.resourceURL else {
        Issue.record("The Fixtures resource bundle isn't available to this test run.")
        return URL(fileURLWithPath: "/nonexistent/Fixtures")
    }
    return resources.appendingPathComponent("Fixtures")
}

/// The smallest tool description: a tool with only a name.
func toolDescription(_ name: String) -> String {
    #"{"serializationVersion": 0, "command": {"commandName": "\#(name)"}}"#
}
