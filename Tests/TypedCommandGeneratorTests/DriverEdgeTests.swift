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

/// The error that `body` throws, or nil if it succeeds.
private func invocationError(_ body: () throws -> Void) -> InvocationError? {
    do {
        try body()
        return nil
    } catch let error as InvocationError {
        return error
    } catch {
        return nil
    }
}

@Suite("Driver edge cases")
struct DriverEdgeTests {
    @Test func aDescriptionThatNamesItselfAsASubcommandIsACycle() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("a.json", toolDescription("a"))
        try scratch.write("a-ext.json", #"{"subcommands": {"me": {"file": "a.json"}}}"#)

        let error = invocationError { _ = try scratch.generate([scratch.path("a.json")]) }

        guard case .compositionCycle = error else {
            Issue.record("Expected a cycle error, got \(String(describing: error))")
            return
        }
    }

    @Test func aCycleThroughThreeDescriptionsIsAnError() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("a.json", toolDescription("a"))
        try scratch.write("a-ext.json", #"{"subcommands": {"b": {"file": "b.json"}}}"#)
        try scratch.write("b.json", toolDescription("b"))
        try scratch.write("b-ext.json", #"{"subcommands": {"c": {"file": "c.json"}}}"#)
        try scratch.write("c.json", toolDescription("c"))
        try scratch.write("c-ext.json", #"{"subcommands": {"a": {"file": "a.json"}}}"#)

        let error = invocationError {
            _ = try scratch.generate(["a.json", "b.json", "c.json"].map(scratch.path))
        }

        guard case .compositionCycle = error else {
            Issue.record("Expected a cycle error, got \(String(describing: error))")
            return
        }
    }

    @Test func aNestedDriversChildKeepsItsRootConformanceAndArgumentTypes() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("outer.json", toolDescription("outer"))
        try scratch.write("outer-ext.json", #"{"subcommands": {"mid": {"file": "mid.json"}}}"#)
        try scratch.write("mid.json", toolDescription("mid"))
        try scratch.write("mid-ext.json", #"{"subcommands": {"leaf": {"file": "leaf.json"}}}"#)
        try scratch.write(
            "leaf.json",
            #"""
            {"serializationVersion": 0,
             "command": {
               "commandName": "leaf",
               "arguments": [
                 {"kind": "option", "valueName": "output", "names": [{"kind": "long", "name": "output"}]}
               ]
             }}
            """#
        )
        try scratch.write("leaf-ext.json", #"{"arguments": [{"path": "output", "type": "file"}], "runnable": ["."]}"#)

        let source = try scratch.generate(["outer.json", "mid.json", "leaf.json"].map(scratch.path))

        #expect(source.contains("struct LeafCommand: OutputCommand, Sendable"))
        #expect(source.contains("struct MidCommand: Sendable"))
        #expect(source.contains("case output(FilePath)"))
        #expect(source.contains("public static func outer("))
        #expect(!source.contains("static func mid("))
        #expect(!source.contains("static func leaf("))
    }

    @Test func oneChildCanBeSharedByTwoDriversUnderDifferentNames() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write("one.json", toolDescription("one"))
        try scratch.write("one-ext.json", #"{"subcommands": {"build": {"file": "shared.json"}}}"#)
        try scratch.write("two.json", toolDescription("two"))
        try scratch.write("two-ext.json", #"{"subcommands": {"compile": {"file": "shared.json"}}}"#)
        try scratch.write("shared.json", toolDescription("shared"))

        let source = try scratch.generate(["one.json", "two.json", "shared.json"].map(scratch.path))

        #expect(source.contains("struct BuildCommand"))
        #expect(source.contains("struct CompileCommand"))
        #expect(source.contains("public static func one("))
        #expect(source.contains("public static func two("))
        #expect(!source.contains("SharedCommand"))
    }

    @Test func aMappingReplacesASubcommandOfTheSameNameInTheDriversOwnDescription() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write(
            "driver.json",
            #"""
            {"serializationVersion": 0,
             "command": {
               "commandName": "driver",
               "subcommands": [{"commandName": "build", "abstract": "Original"}]
             }}
            """#
        )
        try scratch.write("driver-ext.json", #"{"subcommands": {"build": {"file": "child.json"}}}"#)
        try scratch.write(
            "child.json",
            #"{"serializationVersion": 0, "command": {"commandName": "other", "abstract": "Replacement"}}"#
        )

        let source = try scratch.generate(["driver.json", "child.json"].map(scratch.path))

        #expect(source.contains("/// Replacement"))
        #expect(!source.contains("/// Original"))
        #expect(source.components(separatedBy: "struct BuildCommand").count == 2)
    }

    @Test func aSubcommandFileMayBeNamedByAbsolutePath() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.makeDirectory("elsewhere")
        try scratch.write("elsewhere/child.json", toolDescription("child"))
        try scratch.write("driver.json", toolDescription("driver"))
        try scratch.write(
            "driver-ext.json",
            #"{"subcommands": {"build": {"file": "\#(scratch.path("elsewhere/child.json"))"}}}"#
        )

        let source = try scratch.generate([scratch.path("driver.json")])

        #expect(source.contains("struct BuildCommand"))
    }

    @Test func aSubcommandFileMayBeNamedWithADotDotComponent() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.makeDirectory("sub")
        try scratch.write("child.json", toolDescription("child"))
        try scratch.write("sub/driver.json", toolDescription("driver"))
        try scratch.write("sub/driver-ext.json", #"{"subcommands": {"build": {"file": "../child.json"}}}"#)

        let source = try scratch.generate([scratch.path("sub/driver.json")])

        #expect(source.contains("struct BuildCommand"))
    }
}
