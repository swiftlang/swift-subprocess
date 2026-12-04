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

public import Subprocess

/// An error thrown when a command runs but doesn't terminate successfully.
public struct CommandError: Swift.Error, Sendable, CustomStringConvertible {
    /// How the program terminated.
    public let terminationStatus: TerminationStatus

    /// The configuration that was run.
    ///
    /// It is the whole configuration, including its arguments and environment, so code that
    /// logs or reports the error should not print it if either can contain a secret.
    public let configuration: Configuration

    /// A description of the command that is safe to show: by default the executable alone, and for
    /// generated commands the command, its subcommands, and the names of the options and flags
    /// that were set, with no values.
    public let summary: String

    /// Creates an error for a command that ran with `configuration` and terminated as `terminationStatus`.
    ///
    /// - Parameters:
    ///   - terminationStatus: How the program terminated.
    ///   - configuration: The configuration that was run.
    ///   - summary: A description of the command that is safe to show. The default is the
    ///     executable alone, with no arguments.
    public init(
        terminationStatus: TerminationStatus,
        configuration: Configuration,
        summary: String? = nil
    ) {
        self.terminationStatus = terminationStatus
        self.configuration = configuration
        self.summary = summary ?? String(describing: configuration.executable)
    }

    /// A summary of the failure: ``summary`` and how the program terminated.
    ///
    /// It never includes the arguments or the environment, so it is safe to log for a command
    /// whose arguments contain a secret. ``configuration`` still holds them.
    public var description: String {
        "\(self.summary) terminated unsuccessfully: \(self.terminationStatus)"
    }
}
