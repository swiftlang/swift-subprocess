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
import Subprocess
import SubprocessCommands
import Testing

/// Dates, UUIDs, URLs, and a custom type, through the `dates` and `typed` goldens and the `custom`
/// description that the plugin generates and compiles on every build.
@Suite("Typed argument values")
struct TypedValueTests {
    private static let epoch = Date(timeIntervalSince1970: 0)

    @Test func eachDateFormatWritesTheDateInThatFormat() {
        let command = Commands.dates(.iso(Self.epoch), .day(Self.epoch), .epoch(Self.epoch))

        #expect(
            command.configuration().arguments
                == ["--iso", "1970-01-01T00:00:00Z", "--day", "1970-01-01", "--epoch", "0"]
        )
    }

    @Test func aUUIDAUrlAndACustomTypeAreWrittenAsTheirDescriptions() throws {
        let id = try #require(UUID(uuidString: "123E4567-E89B-12D3-A456-426614174000"))
        let server = try #require(URL(string: "https://example.com/api"))

        let command = Commands.typed(.since(Self.epoch), .server(server), .level(.info), id: id)

        #expect(
            command.configuration().arguments
                == [
                    "--since", "1970-01-01T00:00:00Z", "--server", "https://example.com/api",
                    "--level", "info", "123E4567-E89B-12D3-A456-426614174000",
                ]
        )
    }

    @Test func theSummaryNamesTheOptionsButNoneOfTheirValues() throws {
        let id = try #require(UUID(uuidString: "123E4567-E89B-12D3-A456-426614174000"))
        let server = try #require(URL(string: "https://example.com/api"))

        let command = Commands.typed(.since(Self.epoch), .server(server), .level(.info), id: id)

        #expect(command.invocationSummary.hasSuffix(" --since --server --level"))
        for value in ["1970", "example.com", "info", id.uuidString, id.uuidString.lowercased()] {
            #expect(!command.invocationSummary.contains(value), "\(value)")
        }
    }

    @Test func aCustomTypeIsWrittenAsItsDescriptionThroughThePlugin() {
        #expect(Commands.custom(.level(.info)).configuration().arguments == ["--level", "info"])
        #expect(Commands.custom(.level(.debug)).invocationSummary.hasSuffix(" --level"))
    }
}
