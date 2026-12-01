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

#if canImport(System)
import System
#else
import SystemPackage
#endif

// The namespace the generated goldens extend. The goldens are generated with
// `declareNamespace: false`, so it is declared here.
public enum Commands {}

/// The text of `path` as it appears in an argument vector. `FilePath` normalizes separators, so
/// on Windows `/work/pkg` is written `\work\pkg`.
func platformPath(_ path: String) -> String {
    String(describing: FilePath(path))
}
