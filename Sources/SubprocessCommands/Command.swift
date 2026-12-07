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

#if canImport(System)
public import System
#else
public import SystemPackage
#endif

/// A strongly typed description of one runnable invocation of an external
/// program.
///
/// Conform a type to `Command` to describe how to invoke a program. The type's
/// properties capture the flags, options, and arguments the program accepts,
/// so the compiler checks them, and ``configuration()`` turns them into a
/// `Configuration` for Subprocess to run.
///
/// Because ``configuration()`` is a pure function, you can test the exact
/// command line a value produces without launching anything. The same value
/// can also drive an integration test that launches the program, to check that
/// the command can be driven correctly from the typed command.
public protocol Command {
    /// The configuration that runs this command.
    func configuration() -> Configuration

    /// A description of this invocation that is safe to show in an error or a log.
    ///
    /// ``CommandError`` uses it instead of the arguments, which can contain secrets such as
    /// tokens or passwords. The default is the name of the executable alone. A command whose
    /// arguments are known not to contain secrets can override it, and generated commands do:
    /// they report the command and its subcommands and the names of the options and flags that
    /// are set, but never an option's value or a positional argument.
    var invocationSummary: String { get }
}

extension Command {
    /// The name of the executable, with no arguments.
    public var invocationSummary: String {
        String(describing: self.configuration().executable)
    }

    /// The configuration to run: the command's own, with each override that was
    /// given applied.
    ///
    /// A non-`nil` argument replaces the corresponding value in
    /// ``configuration()``; `nil` leaves the command's own value in place.
    package func applyingOverrides(
        environment: Environment?,
        workingDirectory: FilePath?,
        platformOptions: PlatformOptions?
    ) -> Configuration {
        var configuration = self.configuration()
        if let environment {
            configuration.environment = environment
        }
        if let workingDirectory {
            configuration.workingDirectory = workingDirectory
        }
        if let platformOptions {
            configuration.platformOptions = platformOptions
        }
        return configuration
    }

    /// Runs the command and returns the result.
    ///
    /// The `input`, `output`, and `error` parameters, and their defaults, are those
    /// of Subprocess's own `run`. `environment`, `workingDirectory`, and
    /// `platformOptions` replace the value in the command's own configuration
    /// only when you pass one. `throwOnFailure` has no counterpart in `run` and
    /// defaults to `true`.
    ///
    /// - Parameters:
    ///   - environment: The environment to run the program in.
    ///   - workingDirectory: The working directory to run the program in.
    ///   - platformOptions: The platform-specific options to run the program with.
    ///   - input: The input to send to the program.
    ///   - output: The method to use for redirecting standard output.
    ///   - error: The method to use for redirecting standard error.
    ///   - throwOnFailure: When `true`, a termination status other than
    ///     success throws a ``CommandError``. When `false`, inspect
    ///     `ExecutionResult.terminationStatus` on the returned result.
    /// - Returns: The result of running the command.
    /// - Throws: A ``CommandError`` if the program doesn't terminate
    ///   successfully and `throwOnFailure` is `true`, or a `SubprocessError`
    ///   if the program can't be launched.
    public func run<
        Input: InputProtocol,
        Output: OutputProtocol,
        Error: ErrorOutputProtocol
    >(
        environment: Environment? = nil,
        workingDirectory: FilePath? = nil,
        platformOptions: PlatformOptions? = nil,
        input: Input = .none,
        output: Output,
        error: Error = .discarded,
        throwOnFailure: Bool = true
    ) async throws -> ExecutionResult<Void, Output, Error> {
        let configuration = self.applyingOverrides(
            environment: environment,
            workingDirectory: workingDirectory,
            platformOptions: platformOptions
        )

        let result = try await Subprocess.run(
            configuration,
            input: input,
            output: output,
            error: error
        )

        if throwOnFailure && !result.terminationStatus.isSuccess {
            throw CommandError(
                terminationStatus: result.terminationStatus,
                configuration: configuration,
                summary: self.invocationSummary
            )
        }

        return result
    }
}

/// A command whose standard output is meaningful to collect as text.
public protocol OutputCommand: Command {}

extension OutputCommand {
    /// Runs the command and returns its standard output as a string.
    ///
    /// Like `run`, this discards standard error unless you pass `error`.
    ///
    /// - Parameters:
    ///   - environment: The environment to run the program in.
    ///   - workingDirectory: The working directory to run the program in.
    ///   - platformOptions: The platform-specific options to run the program with.
    ///   - limit: The maximum number of bytes to collect.
    ///   - error: The method to use for redirecting standard error.
    ///   - throwOnFailure: When `true`, an unsuccessful termination status
    ///     throws a ``CommandError``.
    /// - Returns: The collected standard output, or `nil` if it can't be
    ///   decoded as text.
    /// - Throws: A ``CommandError`` if the program doesn't terminate
    ///   successfully and `throwOnFailure` is `true`, or a `SubprocessError`
    ///   if the program can't be launched or its output exceeds `limit`.
    public func output<Error: ErrorOutputProtocol>(
        environment: Environment? = nil,
        workingDirectory: FilePath? = nil,
        platformOptions: PlatformOptions? = nil,
        limit: Int,
        error: Error = .discarded,
        throwOnFailure: Bool = true
    ) async throws -> String? {
        let result = try await self.run(
            environment: environment,
            workingDirectory: workingDirectory,
            platformOptions: platformOptions,
            output: .string(limit: limit),
            error: error,
            throwOnFailure: throwOnFailure
        )
        return result.standardOutput
    }

    /// Runs the command and streams its standard output to `body` while the
    /// program is still running.
    ///
    /// The sequence delivers the program's output as it arrives, so `body` can
    /// process large or long-running output without collecting it. The sequence
    /// is valid only for the duration of `body`.
    ///
    /// Errors thrown by `body` are rethrown. An unsuccessful termination status
    /// is reported after `body` returns, so `body` still sees everything the
    /// program wrote before it failed.
    ///
    /// - Parameters:
    ///   - environment: The environment to run the program in.
    ///   - workingDirectory: The working directory to run the program in.
    ///   - platformOptions: The platform-specific options to run the program with.
    ///   - error: The method to use for redirecting standard error.
    ///   - throwOnFailure: When `true`, an unsuccessful termination status
    ///     throws a ``CommandError`` once `body` has returned.
    ///   - body: A closure that consumes the program's standard output.
    /// - Returns: The value returned by `body`.
    /// - Throws: Whatever `body` throws, a ``CommandError`` if the program
    ///   doesn't terminate successfully and `throwOnFailure` is `true`, or a
    ///   `SubprocessError` if the program can't be launched.
    public func output<Error: ErrorOutputProtocol, Result: Sendable>(
        environment: Environment? = nil,
        workingDirectory: FilePath? = nil,
        platformOptions: PlatformOptions? = nil,
        error: Error = .discarded,
        throwOnFailure: Bool = true,
        body: (SubprocessOutputSequence) async throws -> Result
    ) async throws -> Result {
        let configuration = self.applyingOverrides(
            environment: environment,
            workingDirectory: workingDirectory,
            platformOptions: platformOptions
        )

        let result = try await Subprocess.run(
            configuration,
            input: .none,
            output: .sequence,
            error: error
        ) { execution in
            try await body(execution.standardOutput)
        }

        if throwOnFailure && !result.terminationStatus.isSuccess {
            throw CommandError(
                terminationStatus: result.terminationStatus,
                configuration: configuration,
                summary: self.invocationSummary
            )
        }

        return result.closureResult
    }
}
