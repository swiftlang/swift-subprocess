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

private func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: fixturesDirectory().appendingPathComponent(name))
}

/// The goldens live in the GeneratedCommandsTests target, where they are also
/// compiled, so a golden that stops compiling fails the build.
private func goldenDirectory() -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("GeneratedCommandsTests")
        .appendingPathComponent("Generated")
}

/// The golden files live in the source tree, which isn't available when the tests
/// run on a device such as an Android emulator.
private let goldensAvailable = FileManager.default.fileExists(atPath: goldenDirectory().path)

@Suite(
    "Emitter goldens",
    .enabled(if: goldensAvailable, "The golden files are in the source tree, which this test run doesn't have.")
)
struct EmitterGoldenTests {
    /// Run with `UPDATE_GOLDENS=1` to rewrite the golden files.
    ///
    /// The `swift` description is not listed: its generated source is over
    /// 500 KB, far too large to keep as a golden.
    @Test(arguments: [
        "dscl", "getent", "git", "gpg", "installer", "lipo", "make", "pkgbuild",
        "pkgutil", "productbuild", "sha256sum", "strip", "tar", "typed", "dates",
    ])
    func matchesGolden(name: String) throws {
        let info = try ToolInfo.decode(from: fixture("\(name).json"))

        // Not every tool has an extension file.
        let extensions: CommandExtensions
        if let data = try? fixture("\(name)-ext.json") {
            extensions = try CommandExtensions.decode(from: data)
        } else {
            extensions = CommandExtensions()
        }

        let generated = try generateTypedCommands(
            for: [ToolDefinition(info: info, extensions: extensions)],
            options: GeneratorOptions(declareNamespace: false)
        )

        let goldenURL = goldenDirectory().appendingPathComponent("\(name).swift")
        if ProcessInfo.processInfo.environment["UPDATE_GOLDENS"] == "1" {
            try generated.write(to: goldenURL, atomically: true, encoding: .utf8)
        }

        // A Windows checkout may convert the golden's line endings to CRLF; the generator always writes LF.
        let golden = try String(contentsOf: goldenURL, encoding: .utf8)
            .replacingOccurrences(of: "\r\n", with: "\n")
        #expect(generated == golden, "Generated source for \(name) differs from \(goldenURL.path)")
    }
}
