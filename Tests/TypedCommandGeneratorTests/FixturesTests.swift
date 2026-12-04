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

@Suite("Fixtures")
struct FixturesTests {
    @Test func theFixturesDirectoryExistsAndHoldsTheDescriptions() {
        let directory = fixturesDirectory()

        #expect(FileManager.default.fileExists(atPath: directory.path))
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("lipo.json").path))
    }
}
