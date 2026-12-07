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

private func mapping(_ key: String, to file: String) -> String {
    #"{"subcommands": {"\#(key)": {"file": "\#(file)"}}}"#
}

@Suite("Subcommand file diagnostics")
struct SubcommandFileDiagnosticsTests {
    @Test func aMissingSubcommandFileNamesTheDriverTheKeyAndTheFile() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("driver.json", toolDescription("driver"))
        try scratch.write("driver-ext.json", mapping("build", to: "missing.json"))

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), scratch.path("driver.json")])

        #expect(result.status == 1)
        #expect(result.standardError.contains("driver-ext.json"))
        #expect(result.standardError.contains("'build'"))
        #expect(result.standardError.contains("missing.json"))
        #expect(result.standardError.contains("it can't be read"))
    }

    @Test func anInvalidSubcommandFileNamesTheDriverTheKeyAndTheFile() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("driver.json", toolDescription("driver"))
        try scratch.write("driver-ext.json", mapping("build", to: "broken.json"))
        try scratch.write("broken.json", "this is not json")

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), scratch.path("driver.json")])

        #expect(result.status == 1)
        #expect(result.standardError.contains("driver-ext.json"))
        #expect(result.standardError.contains("'build'"))
        #expect(result.standardError.contains("broken.json"))
        #expect(result.standardError.contains("it is not valid"))
    }

    @Test func aNestedDriverNamesItselfNotItsParent() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("outer.json", toolDescription("outer"))
        try scratch.write("outer-ext.json", mapping("x", to: "inner.json"))
        try scratch.write("inner.json", toolDescription("inner"))
        try scratch.write("inner-ext.json", mapping("y", to: "missing.json"))

        let result = GeneratorInvocation.execute(["--output-file", scratch.path("out.swift"), scratch.path("outer.json")])

        #expect(result.status == 1)
        #expect(result.standardError.contains("inner-ext.json"))
        #expect(result.standardError.contains("'y'"))
        #expect(!result.standardError.contains("outer-ext.json"))
    }
}
