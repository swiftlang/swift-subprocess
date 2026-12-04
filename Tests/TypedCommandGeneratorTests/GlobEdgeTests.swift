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

import Testing
import TypedCommandGenerator

@Suite("Glob edge cases")
struct GlobEdgeTests {
    @Test func aLeadingDotComponentIsIgnoredInPatternsAndPaths() {
        #expect(Glob.matches(pattern: "./Commands/*.json", path: "Commands/a.json"))
        #expect(Glob.matches(pattern: "Commands/*.json", path: "./Commands/a.json"))
        #expect(!Glob.matches(pattern: "./Commands/*.json", path: "Other/a.json"))
    }

    @Test func aTrailingDoubleStarMatchesTheDirectoryItselfAndEverythingBelow() {
        #expect(Glob.matches(pattern: "dir/**", path: "dir"))
        #expect(Glob.matches(pattern: "dir/**", path: "dir/a.json"))
        #expect(Glob.matches(pattern: "dir/**", path: "dir/a/b.json"))
        #expect(!Glob.matches(pattern: "dir/**", path: "other/a.json"))
    }

    @Test func adjacentDoubleStarsBehaveAsOne() {
        #expect(Glob.matches(pattern: "**/**/a.json", path: "a.json"))
        #expect(Glob.matches(pattern: "**/**/a.json", path: "x/y/a.json"))
        #expect(!Glob.matches(pattern: "**/**/a.json", path: "x/y/a.txt"))
    }

    @Test func aDoubleStarAloneMatchesEverything() {
        #expect(Glob.matches(pattern: "**", path: "a/b/c.json"))
        #expect(Glob.matches(pattern: "**", path: ""))
    }

    @Test func questionMarkNeverMatchesASeparator() {
        #expect(Glob.matches(pattern: "a?b", path: "axb"))
        #expect(!Glob.matches(pattern: "a?b", path: "a/b"))
    }

    @Test func matchingIsCaseSensitive() {
        #expect(!Glob.matches(pattern: "*.json", path: "A.JSON"))
        #expect(!Glob.matches(pattern: "a.json", path: "A.json"))
        #expect(Glob.matches(pattern: "A.json", path: "A.json"))
    }

    @Test func hiddenFilesAreMatchedLikeAnyOther() {
        #expect(Glob.matches(pattern: "*.json", path: ".hidden.json"))
        #expect(Glob.matches(pattern: "*", path: ".git"))
        #expect(Glob.matches(pattern: "**/*.json", path: ".config/.tool.json"))
    }

    @Test func bracketsAndBracesAreLiteral() {
        #expect(!Glob.matches(pattern: "{a,b}.json", path: "a.json"))
        #expect(Glob.matches(pattern: "{a,b}.json", path: "{a,b}.json"))
        #expect(!Glob.matches(pattern: "[ab].json", path: "a.json"))
        #expect(Glob.matches(pattern: "[ab].json", path: "[ab].json"))
    }

    @Test func anEmptyPatternMatchesOnlyAnEmptyPath() {
        #expect(Glob.matches(pattern: "", path: ""))
        #expect(!Glob.matches(pattern: "", path: "a.json"))
    }
}
