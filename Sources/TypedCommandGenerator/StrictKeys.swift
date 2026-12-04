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

private struct StrictKey: CodingKey {
    let stringValue: String

    var intValue: Int? { nil }

    init?(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        return nil
    }
}

/// The version of the configuration and extension-file formats this generator reads.
let supportedSchemaVersion = 1

/// Rejects a `version` this generator doesn't read, so a file written for a later format can't be misread.
func validateSchemaVersion<Key: CodingKey>(
    _ version: Int?,
    in container: KeyedDecodingContainer<Key>,
    key: Key
) throws {
    guard let version, version != supportedSchemaVersion else { return }
    throw DecodingError.dataCorruptedError(
        forKey: key,
        in: container,
        debugDescription: "Unsupported version \(version); this generator reads version \(supportedSchemaVersion)"
    )
}

/// Rejects a key that the format doesn't define, so that a typo such as `runable` can't silently do nothing.
func rejectUnknownKeys(in decoder: any Decoder, allowed: [String]) throws {
    let container = try decoder.container(keyedBy: StrictKey.self)
    for key in container.allKeys.sorted(by: { $0.stringValue < $1.stringValue })
    where !allowed.contains(key.stringValue) {
        throw DecodingError.dataCorruptedError(
            forKey: key,
            in: container,
            debugDescription:
                "Unknown key '\(key.stringValue)'; the keys are \(allowed.sorted().joined(separator: ", "))"
        )
    }
}
