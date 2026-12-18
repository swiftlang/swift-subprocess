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

/// A custom argument type, named by the `typed` golden and by the `custom` description that the
/// plugin generates. The generated API is public and so names it, so it is public. Like every
/// type used in an `Option` case, it is `Sendable` and `Hashable`, and its `description` is the
/// text that appears on the command line.
public struct TypedLevel: Sendable, Hashable, CustomStringConvertible {
    private let name: String

    public static let debug = TypedLevel(name: "debug")
    public static let info = TypedLevel(name: "info")

    public var description: String { self.name }
}
