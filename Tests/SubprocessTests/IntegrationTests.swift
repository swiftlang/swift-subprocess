//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2025 Apple Inc. and the Swift project authors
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

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Android)
import Android
#elseif canImport(Bionic)
import Bionic
#elseif canImport(Musl)
import Musl
#elseif canImport(WinSDK)
import WinSDK
#endif

import Testing
import Foundation
#if !SUBPROCESS_SINGLE_MODULE
import TestResources
import _SubprocessCShims
#endif
@testable import Subprocess

#if os(Android)
let isAndroid = true
#else
let isAndroid = false
#endif

@Suite("Subprocess Integration (End to End) Tests", .serialized)
struct SubprocessIntegrationTests {
    init() {
        _ = globallyIgnoredSIGPIPE
    }
}

// MARK: - Executable Tests
extension SubprocessIntegrationTests {
    @Test func testExecutableNamed() async throws {
        let message = "Hello, world!"
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: .init(["/c", "echo", message])
        )
        #else
        let setup = TestSetup(
            executable: .name("echo"),
            arguments: .init([message])
        )
        #endif

        // Simple test to make sure we can find a common utility
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 32),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        // https://github.com/swiftlang/swift/issues/77235
        let output = result.standardOutput.trimmingNewLineAndQuotes()
        // Windows echo includes quotes
        #expect(output == message)
    }

    @Test func testExecutableNamedCannotResolve() async throws {
        #if os(Windows)
        let underlying = SubprocessError.WindowsError(win32Error: DWORD(ERROR_FILE_NOT_FOUND))
        #else
        let underlying = Errno(rawValue: ENOENT)
        #endif

        let expectedError: SubprocessError = .executableNotFound(
            "do-not-exist", underlyingError: underlying
        )

        await #expect(throws: expectedError) {
            _ = try await Subprocess.run(.name("do-not-exist"), output: .discarded)
        }
    }

    /// `name(_:)` takes a name to look up on `PATH`, so a value that names a
    /// location instead is rejected rather than resolved against a current
    /// directory. `/` is a path separator on every platform Subprocess supports.
    @Test func testExecutableNameWithPathSeparatorIsRejected() async throws {
        let error = await #expect(throws: SubprocessError.self) {
            _ = try await Subprocess.run(.name("bin/do-not-exist"), output: .discarded)
        }
        #expect(error?.code == .spawnFailed)

        let resolveError = await #expect(throws: SubprocessError.self) {
            _ = try await Executable.name("bin/do-not-exist").resolveExecutablePath(in: .inherit)
        }
        #expect(resolveError?.code == .spawnFailed)
    }

    /// A `PATH` that is set but empty lists no directories, so a name resolves
    /// to nothing rather than falling back to a built-in list of directories.
    @Test func testExecutableNameWithEmptyPathValue() async throws {
        #if os(Windows)
        let name = "cmd.exe"
        #else
        let name = "echo"
        #endif
        let error = await #expect(throws: SubprocessError.self) {
            _ = try await Subprocess.run(
                .name(name),
                environment: .custom(["PATH": ""]),
                output: .discarded
            )
        }
        #expect(error?.code == .executableNotFound)
    }

    @Test func testExecutableAtPath() async throws {
        #if os(Windows)
        let cmdExe = ProcessInfo.processInfo.environment["COMSPEC"] ?? ProcessInfo.processInfo.environment["ComSpec"] ?? ProcessInfo.processInfo.environment["comspec"]

        let setup = TestSetup(
            executable: .path(FilePath(try #require(cmdExe))),
            arguments: .init(["/c", "cd"])
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/pwd"),
            arguments: .init()
        )
        #endif
        let expected = FileManager.default.currentDirectoryPath
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: .max),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        // https://github.com/swiftlang/swift/issues/77235
        let path = result.standardOutput.trimmingNewLineAndQuotes()
        #expect(directory(path, isSameAs: expected))
    }

    @Test func testExecutableAtPathCannotResolve() async throws {
        #if os(Windows)
        let fakePath = FilePath("D:\\does\\not\\exist")
        let underlying = SubprocessError.WindowsError(
            win32Error: DWORD(ERROR_FILE_NOT_FOUND)
        )
        #else
        let fakePath = FilePath("/usr/bin/do-not-exist")
        let underlying = Errno(rawValue: ENOENT)
        #endif

        let expectedError: SubprocessError = .executableNotFound(
            fakePath.string, underlyingError: underlying
        )

        await #expect(throws: expectedError) {
            _ = try await Subprocess.run(.path(fakePath), output: .discarded)
        }
    }

    #if !os(Windows)
    /// Integration test verifying that subprocess execution respects PATH ordering.
    @Test func testPathOrderingIsRespected() async throws {
        // Create temporary directories to simulate a PATH with multiple executables.
        let tempDir = FileManager.default.temporaryDirectory
        let firstDir = tempDir.appendingPathComponent("path-test-first-\(UUID().uuidString)")
        let secondDir = tempDir.appendingPathComponent("path-test-second-\(UUID().uuidString)")

        try FileManager.default.createDirectory(at: firstDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondDir, withIntermediateDirectories: true)

        defer {
            try? FileManager.default.removeItem(at: firstDir)
            try? FileManager.default.removeItem(at: secondDir)
        }

        // Create two different "test-executable" scripts that output different values.
        let executableName = "test-executable-\(UUID().uuidString)"

        // First
        let firstExecutable = firstDir.appendingPathComponent(executableName)
        try """
        #!/bin/sh
        echo "FIRST"
        """.write(to: firstExecutable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: firstExecutable.path())

        // Second
        let secondExecutable = secondDir.appendingPathComponent(executableName)
        try """
        #!/bin/sh
        echo "SECOND"
        """.write(to: secondExecutable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: secondExecutable.path())

        // Run repeatedly to increase chance of catching any ordering issues.
        for _ in 0..<10 {
            let first = try await Subprocess.run(
                .name(executableName),
                environment: .inherit.updating([
                    "PATH": "\(firstDir.path()):\(secondDir.path())"
                ]),
                output: .string(limit: 8)
            )
            #expect(first.terminationStatus.isSuccess)
            #expect(first.standardOutput.trimmingNewLineAndQuotes() == "FIRST")

            let second = try await Subprocess.run(
                .name(executableName),
                environment: .inherit.updating([
                    "PATH": "\(secondDir.path()):\(firstDir.path())"
                ]),
                output: .string(limit: 8)
            )
            #expect(second.terminationStatus.isSuccess)
            #expect(second.standardOutput.trimmingNewLineAndQuotes() == "SECOND")
        }
    }
    #endif
}

// MARK: - Argument Tests
extension SubprocessIntegrationTests {
    @Test func testArgumentsArrayLiteral() async throws {
        let message = "Hello World!"
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo", message]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo \(message)"]
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 32),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        // https://github.com/swiftlang/swift/issues/77235
        let output = result.standardOutput.trimmingNewLineAndQuotes()
        #expect(
            output == message
        )
    }

    @Test func testArgumentsOverride() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: .init(
                executablePathOverride: "apple",
                remainingValues: ["-Command", "[Environment]::GetCommandLineArgs()[0]"]
            )
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: .init(
                executablePathOverride: "apple",
                remainingValues: ["-c", "echo $0"]
            )
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 16),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        // https://github.com/swiftlang/swift/issues/77235
        let output = result.standardOutput.trimmingNewLineAndQuotes()
        #expect(
            output == "apple"
        )
    }

    #if !os(Windows)
    // Windows does not support byte array arguments
    // This test will not compile on Windows
    @Test func testArgumentsFromBytes() async throws {
        let arguments: [UInt8] = Array("Data Content\0".utf8)
        let result = try await Subprocess.run(
            .path("/bin/echo"),
            arguments: .init(
                executablePathOverride: nil,
                remainingValues: [arguments]
            ),
            output: .string(limit: 32)
        )
        #expect(result.terminationStatus.isSuccess)
        // https://github.com/swiftlang/swift/issues/77235
        let output = result.standardOutput
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(
            output == "Data Content"
        )
    }

    /// Byte arrays don't have to end in a null byte. Each one is copied into a
    /// C string of its own length rather than read until a null turns up.
    @Test func testArgumentsFromBytesWithoutNullTerminator() async throws {
        let values = ["a", "bc", "Data Content", String(repeating: "x", count: 100)]
        let result = try await Subprocess.run(
            .path("/bin/sh"),
            arguments: .init(
                executablePathOverride: nil,
                remainingValues: [Array("-c".utf8), Array(#"printf '%s|' "$@""#.utf8), Array("sh".utf8)]
                    + values.map { Array($0.utf8) }
            ),
            output: .string(limit: 1024)
        )
        #expect(result.terminationStatus.isSuccess)
        #expect(result.standardOutput == values.map { "\($0)|" }.joined())
    }

    @Test func testCreateCStringFromBytes() {
        func cString(_ bytes: [UInt8]) -> String {
            let pointer = bytes.createCString()
            defer { pointer.deallocate() }
            return String(cString: pointer)
        }
        #expect(cString([]) == "")
        #expect(cString(Array("abc".utf8)) == "abc")
        #expect(cString(Array("abc\0".utf8)) == "abc")
        // The copy stops at the first null byte, as `strdup` does.
        #expect(cString(Array("ab\0cd".utf8)) == "ab")
    }
    #endif
}

// MARK: - Environment Tests
extension SubprocessIntegrationTests {
    @Test func testEnvironmentInherit() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo %Path%"],
            environment: .inherit
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "printenv PATH"],
            environment: .inherit
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: .max),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        let pathValue = result.standardOutput
        #if os(Windows)
        let expectedPathValue = ProcessInfo.processInfo.environment["Path"] ?? ProcessInfo.processInfo.environment["PATH"] ?? ProcessInfo.processInfo.environment["path"]
        let expected = try #require(expectedPathValue)
        #else
        let expected = try #require(ProcessInfo.processInfo.environment["PATH"])
        #endif

        let pathList = Set(
            pathValue.split(separator: ":")
                .map { String($0).trimmingNewLineAndQuotes() }
        )
        let expectedList = Set(
            expected.split(separator: ":")
                .map { String($0).trimmingNewLineAndQuotes() }
        )
        // https://github.com/swiftlang/swift/issues/77235
        #expect(
            pathList == expectedList
        )
    }

    @Test func testEnvironmentInheritOverride() async throws {
        #if os(Windows)
        let path = "C:\\My\\New\\Home"
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo %HOMEPATH%"],
            environment: .inherit.updating([
                "HOMEPATH": path
            ])
        )
        #else
        let path = "/my/new/home"
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "printenv HOMEPATH"],
            environment: .inherit.updating([
                "HOMEPATH": path
            ])
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 32),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        // https://github.com/swiftlang/swift/issues/77235
        let output = result.standardOutput.trimmingNewLineAndQuotes()
        #expect(
            output == path
        )
    }

    @Test func testEnvironmentInheritOverrideUnsetValue() async throws {
        #if os(Windows)
        // First insert our dummy environment variable
        "SubprocessTest".withCString(encodedAs: UTF16.self) { keyW in
            "value".withCString(encodedAs: UTF16.self) { valueW in
                _ = SetEnvironmentVariableW(keyW, valueW)
            }
        }
        defer {
            "SubprocessTest".withCString(encodedAs: UTF16.self) { keyW in
                _ = SetEnvironmentVariableW(keyW, nil)
            }
        }

        var setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo %SubprocessTest%"],
            environment: .inherit
        )
        #else
        // First insert our dummy environment variable
        setenv("SubprocessTest", "value", 1);
        defer {
            unsetenv("SubprocessTest")
        }

        var setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "printenv SubprocessTest"],
            environment: .inherit
        )
        #endif
        // First make sure child process actually inherited SubprocessTest
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 32),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        // https://github.com/swiftlang/swift/issues/77235
        let output = result.standardOutput.trimmingNewLineAndQuotes()
        #expect(output == "value")

        // Now make sure we can remove `SubprocessTest`
        #if os(Windows)
        setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo %SubprocessTest%"],
            environment: .inherit
                .updating(["SubprocessTest": nil])
        )
        #else
        setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "printenv SubprocessTest"],
            environment: .inherit
                .updating(["SubprocessTest": nil])
        )
        #endif
        let result2 = try await _run(
            setup,
            input: .none,
            output: .string(limit: 32),
            error: .discarded
        )
        // The new echo/printenv should not find `SubprocessTest`
        #if os(Windows)
        #expect(result2.standardOutput.trimmingNewLineAndQuotes() == "%SubprocessTest%")
        #else
        #expect(result2.terminationStatus == .exited(1))
        #endif
    }

    @Test(
        // Make sure we don't accidentally have this dummy value
        .enabled(if: ProcessInfo.processInfo.environment["SystemRoot"] != nil)
    )
    func testEnvironmentCustom() async throws {
        #if os(Windows)
        let pathValue = ProcessInfo.processInfo.environment["Path"] ?? ProcessInfo.processInfo.environment["PATH"] ?? ProcessInfo.processInfo.environment["path"]
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "set"],
            environment: .custom([
                "Path": try #require(pathValue),
                "ComSpec": try #require(ProcessInfo.processInfo.environment["ComSpec"]),
            ])
        )
        #else
        let setup = TestSetup(
            executable: .path("/usr/bin/printenv"),
            arguments: [],
            environment: .custom([
                "PATH": "/bin:/usr/bin"
            ])
        )
        #endif

        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: .max),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        let output = result.standardOutput.trimmingNewLineAndQuotes()
        #if os(Windows)
        // Make sure the newly launched process does
        // NOT have `SystemRoot` in environment
        #expect(!output.contains("SystemRoot"))
        #else
        // There shouldn't be any other environment variables besides
        // `PATH` that we set
        // https://github.com/swiftlang/swift/issues/77235
        #expect(
            output == "PATH=/bin:/usr/bin"
        )
        #endif
    }

    @Test func testEnvironmentCustomUpdating() async throws {
        #if os(Windows)
        let pathValue = ProcessInfo.processInfo.environment["Path"] ?? ProcessInfo.processInfo.environment["PATH"] ?? ProcessInfo.processInfo.environment["path"]
        let customPath = "C:\\Custom\\Path"
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo %CUSTOMPATH%"],
            environment: .custom([
                "Path": try #require(pathValue),
                "ComSpec": try #require(ProcessInfo.processInfo.environment["ComSpec"]),
            ]).updating([
                "CUSTOMPATH": customPath
            ])
        )
        #else
        let customPath = "/custom/path"
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "printenv CUSTOMPATH"],
            environment: .custom([
                "PATH": "/bin:/usr/bin"
            ]).updating([
                "CUSTOMPATH": customPath
            ])
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 32),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        let output = result.standardOutput.trimmingNewLineAndQuotes()
        #expect(
            output == customPath
        )
    }

    @Test func testEnvironmentCustomUpdatingUnsetValue() async throws {
        #if os(Windows)
        let pathValue = ProcessInfo.processInfo.environment["Path"] ?? ProcessInfo.processInfo.environment["PATH"] ?? ProcessInfo.processInfo.environment["path"]
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo %REMOVEME%"],
            environment: .custom([
                "Path": try #require(pathValue),
                "ComSpec": try #require(ProcessInfo.processInfo.environment["ComSpec"]),
                "REMOVEME": "value",
            ]).updating([
                "REMOVEME": nil
            ])
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "printenv REMOVEME"],
            environment: .custom([
                "PATH": "/bin:/usr/bin",
                "REMOVEME": "value",
            ]).updating([
                "REMOVEME": nil
            ])
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 32),
            error: .discarded
        )
        #if os(Windows)
        #expect(result.standardOutput.trimmingNewLineAndQuotes() == "%REMOVEME%")
        #else
        #expect(result.terminationStatus == .exited(1))
        #endif
    }

    #if !os(Windows)
    @Test func testEnvironmentRawBytesUpdating() async throws {
        let customValue = "rawbytes_value"
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "printenv CUSTOMVAR"],
            environment: .custom([
                Array("PATH=/bin:/usr/bin\0".utf8)
            ]).updating([
                "CUSTOMVAR": customValue
            ])
        )
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 32),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        let output = result.standardOutput.trimmingNewLineAndQuotes()
        #expect(
            output == customValue
        )
    }

    @Test func testEnvironmentRawBytesUpdatingUnsetValue() async throws {
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "printenv REMOVEME"],
            environment: .custom([
                Array("PATH=/bin:/usr/bin\0".utf8),
                Array("REMOVEME=value\0".utf8),
            ]).updating([
                "REMOVEME": nil
            ])
        )
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 32),
            error: .discarded
        )
        #expect(result.terminationStatus == .exited(1))
    }

    /// Raw environment entries don't have to end in a null byte.
    @Test func testEnvironmentRawBytesWithoutNullTerminator() async throws {
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "printf '%s|%s' \"$FIRST\" \"$SECOND\""],
            environment: .custom([
                Array("FIRST=1".utf8),
                Array("SECOND=two".utf8),
            ])
        )
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 32),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        #expect(result.standardOutput == "1|two")
    }

    @Test func testEnvironmentPathWithNonDirectoryPaths() async throws {
        // This test makes sure we can handle environment path value like
        // PATH="$PATH:$HOME/Desktop/.DS_Store"
        // posix_spawn returns ENOTDIR in this case because `.DS_Store` is a valid
        // file, but not a directory so it can't append the executable name.
        // Such an entry must be skipped, letting a later entry win.
        let setup = TestSetup(
            executable: .name("echo"),
            arguments: ["testEnvironmentPathWithNonDirectoryPaths"],
            environment: .inherit.updating([
                // /bin/ls is a valid file, but not directory
                "PATH": "/bin/ls:/bin"
            ])
        )

        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 64),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        #expect(result.standardOutput.trimmingNewLineAndQuotes() == "testEnvironmentPathWithNonDirectoryPaths")
    }
    #endif
}

// MARK: - Working Directory Tests
extension SubprocessIntegrationTests {
    @Test func testWorkingDirectoryDefaultValue() async throws {
        // By default we should use the working directory of the parent process
        let workingDirectory = FileManager.default.currentDirectoryPath
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "cd"],
            workingDirectory: nil
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/pwd"),
            arguments: [],
            workingDirectory: nil
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: .max),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        // There shouldn't be any other environment variables besides
        // `PATH` that we set
        // https://github.com/swiftlang/swift/issues/77235
        let path = result.standardOutput.trimmingNewLineAndQuotes()
        #expect(directory(path, isSameAs: workingDirectory))
    }

    @Test func testWorkingDirectoryCustomValue() async throws {
        let workingDirectory = FilePath(
            FileManager.default.temporaryDirectory._fileSystemPath
        )
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "cd"],
            workingDirectory: workingDirectory
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/pwd"),
            arguments: [],
            workingDirectory: workingDirectory
        )
        #endif

        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: .max),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        // There shouldn't be any other environment variables besides
        // `PATH` that we set
        let resultPath = result.standardOutput.trimmingNewLineAndQuotes()
        #if canImport(Darwin)
        // On Darwin, /var is linked to /private/var; /tmp is linked to /private/tmp
        var expected = workingDirectory
        if expected.starts(with: "/var") || expected.starts(with: "/tmp") {
            expected = FilePath("/private").appending(expected.components)
        }
        #expect(
            FilePath(resultPath) == expected
        )
        #else
        #expect(
            FilePath(resultPath) == workingDirectory
        )
        #endif
    }

    @Test func testWorkingDirectoryInvalidValue() async throws {
        #if os(Windows)
        let invalidPath: FilePath = FilePath(#"X:\Does\Not\Exist"#)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "cd"],
            workingDirectory: invalidPath
        )
        let underlying = SubprocessError.WindowsError(win32Error: DWORD(ERROR_DIRECTORY))
        let expectedError: SubprocessError = .failedToChangeWorkingDirectory(
            #"X:\Does\Not\Exist"#, underlyingError: underlying
        )
        #else
        let invalidPath: FilePath = FilePath("/does/not/exist")
        let setup = TestSetup(
            executable: .path("/bin/pwd"),
            arguments: [],
            workingDirectory: invalidPath
        )
        let underlying = Errno(rawValue: ENOENT)
        let expectedError: SubprocessError = .failedToChangeWorkingDirectory(
            "/does/not/exist", underlyingError: underlying
        )
        #endif

        await #expect(throws: expectedError) {
            _ = try await _run(setup, input: .none, output: .string(limit: .max), error: .discarded)
        }
    }

    #if !os(Windows)
    /// A path that exists but is not a directory is reported as `ENOTDIR`, not as
    /// a missing executable.
    ///
    /// Both working-directory validation routes have to reach this conclusion:
    /// the `O_SEARCH`/`O_PATH` open fails with `ENOTDIR` because both imply
    /// `O_DIRECTORY`, and the `stat` route has to check the file type explicitly
    /// because `access(X_OK)` succeeds on an executable regular file.
    @Test func testWorkingDirectoryIsNotADirectory() async throws {
        let notADirectory = "/bin/sh"
        let expectedError: SubprocessError = .failedToChangeWorkingDirectory(
            notADirectory,
            underlyingError: Errno(rawValue: ENOTDIR)
        )
        await #expect(throws: expectedError) {
            _ = try await _run(
                TestSetup(
                    executable: .path("/bin/pwd"),
                    arguments: [],
                    workingDirectory: FilePath(notADirectory)
                ),
                input: .none,
                output: .string(limit: .max),
                error: .discarded
            )
        }
    }

    /// `chdir` needs only execute (search) permission on a directory, so a
    /// directory this process may search but not read must still be usable as a
    /// working directory.
    ///
    /// This guards the descriptor the `fchdir` file action is built from: opening
    /// it `O_RDONLY` would reject such a directory, which is why the shim asks
    /// for `O_SEARCH`/`O_PATH` instead.
    @Test(
        .enabled(
            if: geteuid() != 0,
            "root bypasses directory permission checks, so this would pass vacuously"
        )
    )
    func testWorkingDirectoryWithExecuteOnlyPermission() async throws {
        let directoryPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("subprocess-execute-only-\(randomString(length: 12, lettersOnly: true))")
            ._fileSystemPath
        try FileManager.default.createDirectory(
            atPath: directoryPath,
            withIntermediateDirectories: true
        )
        defer {
            // Restore read permission first: the directory cannot be removed
            // while its contents are unreadable.
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o700],
                ofItemAtPath: directoryPath
            )
            try? FileManager.default.removeItem(atPath: directoryPath)
        }
        // Searchable, but not readable.
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o111],
            ofItemAtPath: directoryPath
        )
        // Confirm the premise: an O_RDONLY open of this directory is refused,
        // so a passing test really does exercise the execute-only case. The
        // descriptor and `errno` are captured together, since #expect may run
        // code that clobbers `errno` between the two.
        let (readOnlyDescriptor, readOnlyError) = directoryPath.withCString {
            (path) -> (CInt, CInt) in
            let descriptor = open(path, O_RDONLY | O_DIRECTORY)
            return (descriptor, descriptor == -1 ? errno : 0)
        }
        if readOnlyDescriptor != -1 {
            close(readOnlyDescriptor)
        }
        #expect(readOnlyDescriptor == -1)
        #expect(readOnlyError == EACCES)

        let workingDirectory = FilePath(directoryPath)
        let result = try await _run(
            TestSetup(
                executable: .path("/bin/pwd"),
                arguments: [],
                workingDirectory: workingDirectory
            ),
            input: .none,
            output: .string(limit: .max),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        let resultPath = result.standardOutput.trimmingNewLineAndQuotes()
        #if canImport(Darwin)
        // On Darwin, /var is linked to /private/var; /tmp is linked to /private/tmp
        var expected = workingDirectory
        if expected.starts(with: "/var") || expected.starts(with: "/tmp") {
            expected = FilePath("/private").appending(expected.components)
        }
        #expect(FilePath(resultPath) == expected)
        #else
        #expect(FilePath(resultPath) == workingDirectory)
        #endif
    }

    /// A directory the process cannot search at all is reported as `EACCES`, not
    /// as a missing executable.
    ///
    /// This is the counterpart to
    /// ``testWorkingDirectoryWithExecuteOnlyPermission()``: that one proves the
    /// check is not too strict, this one proves it is not too lax. Only a real
    /// `O_SEARCH` (Darwin, FreeBSD) rejects such a directory on open; where the
    /// flags fall back to `O_PATH` the kernel checks no permission on the target,
    /// so the open succeeds and only an explicit searchability check catches it.
    /// Without that check the `fchdir` file action fails `EACCES` in the child,
    /// and because `EACCES` is a try-the-next-candidate errno the caller would be
    /// told the executable does not exist.
    @Test(
        .enabled(
            if: geteuid() != 0,
            "root bypasses directory permission checks, so this would pass vacuously"
        )
    )
    func testWorkingDirectoryWithoutSearchPermission() async throws {
        let directoryPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("subprocess-unsearchable-\(randomString(length: 12, lettersOnly: true))")
            ._fileSystemPath
        try FileManager.default.createDirectory(
            atPath: directoryPath,
            withIntermediateDirectories: true
        )
        defer {
            // Restore permissions first: the directory cannot be removed while it
            // cannot be searched.
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o700],
                ofItemAtPath: directoryPath
            )
            try? FileManager.default.removeItem(atPath: directoryPath)
        }
        // Neither readable nor searchable.
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o000],
            ofItemAtPath: directoryPath
        )

        let expectedError: SubprocessError = .failedToChangeWorkingDirectory(
            directoryPath,
            underlyingError: Errno(rawValue: EACCES)
        )
        await #expect(throws: expectedError) {
            _ = try await _run(
                TestSetup(
                    executable: .path("/bin/pwd"),
                    arguments: [],
                    workingDirectory: FilePath(directoryPath)
                ),
                input: .none,
                output: .string(limit: .max),
                error: .discarded
            )
        }
    }
    #endif // !os(Windows)
}

// MARK: - Input Tests
extension SubprocessIntegrationTests {
    @Test func testNoInput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "more"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        let catResult = try await _run(
            setup,
            input: .none,
            output: .string(limit: 16),
            error: .discarded
        )
        #expect(catResult.terminationStatus.isSuccess)
        // We should have read exactly 0 bytes
        #expect(catResult.standardOutput == "")
    }

    @Test func testStringInput() async throws {
        let content = randomString(length: 100_000)
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: [
                "-Command",
                "while (($c = [Console]::In.Read()) -ne -1) { [Console]::Out.Write([char]$c);  [Console]::Out.Flush() }",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        let catResult = try await _run(
            setup,
            input: .string(content, using: UTF8.self),
            output: .string(limit: .max),
            error: .discarded
        )
        #expect(catResult.terminationStatus.isSuccess)
        // Output should match the input content
        #expect(
            catResult.standardOutput.trimmingNewLineAndQuotes() == content
        )
    }

    @Test func testArrayInput() async throws {
        let content = randomString(length: 64)
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "more"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        let catResult = try await _run(
            setup,
            input: .array(Array(content.utf8)),
            output: .string(limit: .max),
            error: .discarded
        )
        #expect(catResult.terminationStatus.isSuccess)
        // Output should match the input content
        #expect(
            catResult.standardOutput.trimmingNewLineAndQuotes() == content.trimmingNewLineAndQuotes()
        )
    }

    #if SubprocessFoundation
    @Test func testFileDescriptorInput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x*",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        // Make sure we can read long text from standard input
        let expected: Data = try Data(
            contentsOf: URL(filePath: theMysteriousIsland.string)
        )
        let text: FileDescriptor = try .open(
            theMysteriousIsland,
            .readOnly
        )
        let cat = try await _run(
            setup,
            input: .fileDescriptor(text, closeAfterSpawningProcess: true),
            output: .data(limit: 2048 * 1024),
            error: .discarded
        )
        #expect(cat.terminationStatus.isSuccess)
        // Make sure we read all bytes
        #expect(cat.standardOutput == expected)
    }
    #endif

    #if SubprocessFoundation
    @Test func testDataInput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x*",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        // Make sure we can read long text as Sequence
        let expected: Data = try Data(
            contentsOf: URL(filePath: theMysteriousIsland.string)
        )
        let catResult = try await _run(
            setup,
            input: .data(expected),
            output: .data(limit: 2048 * 1024),
            error: .discarded
        )
        #expect(catResult.terminationStatus.isSuccess)
        #expect(catResult.standardOutput.count == expected.count)
        #expect(Array(catResult.standardOutput) == Array(expected))
    }
    #endif

    @Test func testSpanInput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x*",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        let expected: Data = try Data(
            contentsOf: URL(filePath: theMysteriousIsland.string)
        )
        // TODO: Pass `expected.span` directly to `_run()`.
        // https://github.com/swiftlang/swift/issues/90259
        let ptr = expected.withUnsafeBytes { return $0 }
        let span: Span<UInt8> = Span(_unsafeBytes: ptr)
        let catResult = try await _run(
            setup,
            input: span,
            output: .bytes(limit: 2048 * 1024),
            error: .discarded
        )
        #expect(catResult.terminationStatus.isSuccess)
        #expect(catResult.standardOutput.count == expected.count)
        #expect(catResult.standardOutput == Array(expected))
    }

    #if SubprocessFoundation
    @Test func testAsyncSequenceInput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x*",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        let chunkSize = 4096
        // Make sure we can read long text as AsyncSequence
        let expected: Data = try Data(
            contentsOf: URL(filePath: theMysteriousIsland.string)
        )
        let stream: AsyncStream<Data> = AsyncStream { continuation in
            Task<Void, Never>.detached {
                var currentStart = 0
                while currentStart + chunkSize < expected.count {
                    continuation.yield(expected[currentStart..<currentStart + chunkSize])
                    currentStart += chunkSize
                }
                if expected.count - currentStart > 0 {
                    continuation.yield(expected[currentStart..<expected.count])
                }
                continuation.finish()
            }
        }
        let catResult = try await _run(
            setup,
            input: .sequence(stream),
            output: .data(limit: 2048 * 1024),
            error: .discarded
        )
        #expect(catResult.terminationStatus.isSuccess)
        #expect(catResult.standardOutput == expected)
    }
    #endif

    @Test func testStandardInputWriterInput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x*",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        let expected: Data = try Data(
            contentsOf: URL(filePath: theMysteriousIsland.string)
        )
        let result = try await _run(
            setup,
            input: .inputWriter,
            output: .sequence,
            error: .discarded
        ) { execution in
            async let buffer = {
                var _buffer = Data()
                for try await chunk in execution.standardOutput {
                    let currentChunk = chunk.withUnsafeBytes { Data($0) }
                    _buffer += currentChunk
                }
                return _buffer
            }()

            _ = try await execution.standardInputWriter.write(Array(expected))
            try await execution.standardInputWriter.finish()

            return try await buffer
        }
        #expect(result.terminationStatus.isSuccess)
        #expect(result.closureResult == expected)
    }

    @Test func testNoInputTriggersEOF() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: [
                "-Command",
                """
                $in = [Console]::In
                while (($line = $in.ReadLine()) -ne $null) {
                    Write-Output "unexpected input $line"
                }
                exit 0
                """,
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: [
                "-c",
                """
                set -eu
                while read -r line; do
                    echo "unexpected input $line"
                done
                exit 0
                """,
            ]
        )
        #endif

        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: .max),
            error: .string(limit: .max)
        )
        #expect(result.terminationStatus.isSuccess)
        #expect(result.standardOutput.trimmingNewLineAndQuotes().isEmpty == true)
        #if !os(Windows)
        // cmd.exe emits an error
        #expect(result.standardError.trimmingNewLineAndQuotes().isEmpty == true)
        #endif
    }

    #if !os(Windows)
    @Test func testStringInputWhenChildClosesStandardInputEarly() async throws {
        // Far more than a pipe buffer holds, so the write is still in progress
        // when the child exits and fails with EPIPE (SIGPIPE is ignored in tests).
        let content = String(repeating: "line\n", count: 1_000_000)
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "read -r line; echo \"$line\""]
        )
        do {
            let result = try await _run(
                setup,
                input: .string(content, using: UTF8.self),
                output: .string(limit: .max),
                error: .discarded
            )
            #expect(result.terminationStatus.isSuccess)
            #expect(result.standardOutput.trimmingNewLineAndQuotes() == "line")
        } catch let error as SubprocessError {
            // Previously the input writer was never closed on this path, which
            // crashed in the descriptor's deinit instead of reaching here.
            #expect(error.code == .failedToWriteToSubprocess)
        }
    }
    #endif
}

// MARK: - Standard Input Writer Lifetime Tests

extension SubprocessIntegrationTests {
    @Test func testStandardInputWriterRejectsWritesAfterFinish() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "findstr x*"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        let result = try await _run(
            setup,
            input: .inputWriter,
            output: .string(limit: 1024),
            error: .discarded
        ) { execution in
            let writer = execution.standardInputWriter
            _ = try await writer.write("Hello, world!\n")
            try await writer.finish()
            // Writing after finish() must throw, not silently no-op or crash.
            let afterFinishError = await #expect(throws: SubprocessError.self) {
                _ = try await writer.write("after finish")
            }
            #expect(afterFinishError?.code == .failedToWriteToSubprocess)
            // finish() is idempotent.
            try await writer.finish()
        }
        #expect(result.terminationStatus.isSuccess)
        #expect(result.standardOutput.contains("Hello, world!"))
    }
}

// MARK: - Output Tests
extension SubprocessIntegrationTests {
    @Test func testDiscardedOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo hello world"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo hello world"]
        )
        #endif
        let echoResult = try await _run(
            setup,
            input: .none,
            output: .discarded,
            error: .discarded
        )
        #expect(echoResult.terminationStatus.isSuccess)
    }

    #if SubprocessFoundation
    @Test func testStringOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x*",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        // Make sure we can read long text as Sequence
        let expected: Data = try Data(
            contentsOf: URL(filePath: theMysteriousIsland.string)
        )
        let catResult = try await _run(
            setup,
            input: .data(expected),
            output: .string(limit: 2048 * 1024, encoding: UTF8.self),
            error: .discarded
        )
        let output = catResult.standardOutput.trimmingNewLineAndQuotes()
        #expect(
            output
                == String(
                    decoding: expected,
                    as: Unicode.UTF8.self
                ).trimmingNewLineAndQuotes()
        )
    }
    #endif

    @Test func testStringOutputExceedsLimit() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x*",
                theMysteriousIsland.string,
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: [theMysteriousIsland.string]
        )
        #endif

        await #expect(throws: SubprocessError.outputLimitExceeded(limit: 16)) {
            _ = try await _run(
                setup,
                input: .none,
                output: .string(limit: 16),
                error: .discarded
            )
        }
    }

    @Test func testOutputLimitLargerThanMemory() async throws {
        // A limit is an upper bound, not an allocation size: collecting a few
        // bytes with a huge limit must not try to reserve the whole limit.
        let limit = 1 << 50
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo hello"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/echo"),
            arguments: ["hello"]
        )
        #endif
        let stringResult = try await _run(
            setup,
            input: .none,
            output: .string(limit: limit),
            error: .string(limit: limit)
        )
        #expect(stringResult.standardOutput.trimmingNewLineAndQuotes() == "hello")
        #expect(stringResult.standardError == "")

        let bytesResult = try await _run(
            setup,
            input: .none,
            output: .bytes(limit: limit),
            error: .discarded
        )
        #expect(String(decoding: bytesResult.standardOutput, as: UTF8.self).trimmingNewLineAndQuotes() == "hello")
    }

    #if SubprocessFoundation
    @Test func testBytesOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x*",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        // Make sure we can read long text as Sequence
        let expected: Data = try Data(
            contentsOf: URL(filePath: theMysteriousIsland.string)
        )
        let catResult = try await _run(
            setup,
            input: .data(expected),
            output: .bytes(limit: 2048 * 1024),
            error: .discarded
        )
        #expect(
            catResult.standardOutput == Array(expected)
        )
    }
    #endif

    @Test func testBytesOutputExceedsLimit() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x*",
                theMysteriousIsland.string,
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: [theMysteriousIsland.string]
        )
        #endif

        await #expect(throws: SubprocessError.outputLimitExceeded(limit: 16)) {
            _ = try await _run(
                setup,
                input: .none,
                output: .bytes(limit: 16),
                error: .discarded
            )
        }
    }

    @Test func testFileDescriptorOutput() async throws {
        let expected = randomString(length: 32)
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo \(expected)"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo \(expected)"]
        )
        #endif

        let outputFilePath = FilePath(FileManager.default.temporaryDirectory._fileSystemPath)
            .appending("Test.out")
        if FileManager.default.fileExists(atPath: outputFilePath.string) {
            try FileManager.default.removeItem(atPath: outputFilePath.string)
        }
        let outputFile: FileDescriptor = try .open(
            outputFilePath,
            .readWrite,
            options: .create,
            permissions: [.ownerReadWrite, .groupReadWrite]
        )
        let echoResult = try await outputFile.closeAfter {
            let echoResult = try await _run(
                setup,
                input: .none,
                output: .fileDescriptor(
                    outputFile,
                    closeAfterSpawningProcess: false
                ),
                error: .discarded
            )
            #expect(echoResult.terminationStatus.isSuccess)
            return echoResult
        }
        let outputData: Data = try Data(
            contentsOf: URL(filePath: outputFilePath.string)
        )
        let output = try #require(
            String(data: outputData, encoding: .utf8)
        ).trimmingNewLineAndQuotes()
        #expect(echoResult.terminationStatus.isSuccess)
        #expect(output == expected)
    }

    @Test(.disabled("Cannot ever safely call unbalanced close() on the same fd")) func testFileDescriptorOutputAutoClose() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo Hello World"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo Hello World"]
        )
        #endif
        let outputFilePath = FilePath(FileManager.default.temporaryDirectory._fileSystemPath)
            .appending("Test.out")
        if FileManager.default.fileExists(atPath: outputFilePath.string) {
            try FileManager.default.removeItem(atPath: outputFilePath.string)
        }
        let outputFile: FileDescriptor = try .open(
            outputFilePath,
            .readWrite,
            options: .create,
            permissions: [.ownerReadWrite, .groupReadWrite]
        )
        let echoResult = try await _run(
            setup,
            input: .none,
            output: .fileDescriptor(
                outputFile,
                closeAfterSpawningProcess: true
            ),
            error: .discarded
        )
        #expect(echoResult.terminationStatus.isSuccess)
        // Make sure the file descriptor is already closed
        #expect(throws: Errno.badFileDescriptor) {
            try outputFile.close()
        }
    }

    #if SubprocessFoundation
    @Test func testDataOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x*",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        // Make sure we can read long text as Sequence
        let expected: Data = try Data(
            contentsOf: URL(filePath: theMysteriousIsland.string)
        )
        let catResult = try await _run(
            setup,
            input: .data(expected),
            output: .data(limit: 2048 * 1024),
            error: .discarded
        )
        #expect(
            catResult.standardOutput == expected
        )
    }

    @Test func testDataOutputExceedsLimit() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x*",
                theMysteriousIsland.string,
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: [theMysteriousIsland.string]
        )
        #endif

        await #expect(throws: SubprocessError.outputLimitExceeded(limit: 16)) {
            _ = try await _run(
                setup,
                input: .none,
                output: .data(limit: 16),
                error: .discarded
            )
        }
    }
    #endif

    #if SubprocessFoundation
    @Test func testStringErrorOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x* 1>&2",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "cat 1>&2"]
        )
        #endif
        // Make sure we can read long text as Sequence
        let expected: Data = try Data(
            contentsOf: URL(filePath: theMysteriousIsland.string)
        )
        let catResult = try await _run(
            setup,
            input: .data(expected),
            output: .discarded,
            error: .string(limit: 2048 * 1024, encoding: UTF8.self)
        )
        let output = catResult.standardError.trimmingNewLineAndQuotes()
        #expect(
            output
                == String(
                    decoding: expected,
                    as: Unicode.UTF8.self
                ).trimmingNewLineAndQuotes()
        )
    }
    #endif

    @Test func testStringErrorOutputExceedsLimit() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x* \(theMysteriousIsland.string) 1>&2",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "cat \(theMysteriousIsland.string) 1>&2"]
        )
        #endif

        await #expect(throws: SubprocessError.outputLimitExceeded(limit: 16)) {
            _ = try await _run(
                setup,
                input: .none,
                output: .discarded,
                error: .string(limit: 16)
            )
        }
    }

    #if SubprocessFoundation
    @Test func testBytesErrorOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x* 1>&2",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "cat 1>&2"]
        )
        #endif
        // Make sure we can read long text as Sequence
        let expected: Data = try Data(
            contentsOf: URL(filePath: theMysteriousIsland.string)
        )
        let catResult = try await _run(
            setup,
            input: .data(expected),
            output: .discarded,
            error: .bytes(limit: 2048 * 1024)
        )
        #expect(
            catResult.standardError == Array(expected)
        )
    }
    #endif

    @Test func testBytesErrorOutputExceedsLimit() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x* \(theMysteriousIsland.string) 1>&2",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "cat \(theMysteriousIsland.string) 1>&2"]
        )
        #endif

        await #expect(throws: SubprocessError.outputLimitExceeded(limit: 16)) {
            _ = try await _run(
                setup,
                input: .none,
                output: .discarded,
                error: .bytes(limit: 16)
            )
        }
    }

    @Test func testFileDescriptorErrorOutput() async throws {
        let expected = randomString(length: 32)
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo \(expected) 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo \(expected) 1>&2"]
        )
        #endif

        let outputFilePath = FilePath(FileManager.default.temporaryDirectory._fileSystemPath)
            .appending("TestError.out")
        if FileManager.default.fileExists(atPath: outputFilePath.string) {
            try FileManager.default.removeItem(atPath: outputFilePath.string)
        }
        let outputFile: FileDescriptor = try .open(
            outputFilePath,
            .readWrite,
            options: .create,
            permissions: [.ownerReadWrite, .groupReadWrite]
        )
        let echoResult = try await outputFile.closeAfter {
            let echoResult = try await _run(
                setup,
                input: .none,
                output: .discarded,
                error: .fileDescriptor(
                    outputFile,
                    closeAfterSpawningProcess: false
                )
            )
            #expect(echoResult.terminationStatus.isSuccess)
            return echoResult
        }
        let outputData: Data = try Data(
            contentsOf: URL(filePath: outputFilePath.string)
        )
        let output = try #require(
            String(data: outputData, encoding: .utf8)
        ).trimmingNewLineAndQuotes()
        #expect(echoResult.terminationStatus.isSuccess)
        #expect(output == expected)
    }

    @Test(.disabled("Cannot ever safely call unbalanced close() on the same fd")) func testFileDescriptorErrorOutputAutoClose() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo Hello World", "1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo Hello World", "1>&2"]
        )
        #endif
        let outputFilePath = FilePath(FileManager.default.temporaryDirectory._fileSystemPath)
            .appending("TestError.out")
        if FileManager.default.fileExists(atPath: outputFilePath.string) {
            try FileManager.default.removeItem(atPath: outputFilePath.string)
        }
        let outputFile: FileDescriptor = try .open(
            outputFilePath,
            .readWrite,
            options: .create,
            permissions: [.ownerReadWrite, .groupReadWrite]
        )
        let echoResult = try await _run(
            setup,
            input: .none,
            output: .discarded,
            error: .fileDescriptor(
                outputFile,
                closeAfterSpawningProcess: true
            )
        )
        #expect(echoResult.terminationStatus.isSuccess)
        // Make sure the file descriptor is already closed
        #expect(throws: Errno.badFileDescriptor) {
            try outputFile.close()
        }
    }

    @Test func testFileDescriptorOutputErrorToSameFile() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo Hello Stdout & echo Hello Stderr 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo Hello Stdout; echo Hello Stderr 1>&2"]
        )
        #endif

        let outputFilePath = FilePath(FileManager.default.temporaryDirectory._fileSystemPath)
            .appending("TestOutputErrorCombined.out")
        if FileManager.default.fileExists(atPath: outputFilePath.string) {
            try FileManager.default.removeItem(atPath: outputFilePath.string)
        }
        let outputFile: FileDescriptor = try .open(
            outputFilePath,
            .readWrite,
            options: .create,
            permissions: [.ownerReadWrite, .groupReadWrite]
        )
        let echoResult = try await _run(
            setup,
            input: .none,
            output: .fileDescriptor(
                outputFile,
                closeAfterSpawningProcess: true
            ),
            error: .fileDescriptor(
                outputFile,
                closeAfterSpawningProcess: true
            )
        )
        #expect(echoResult.terminationStatus.isSuccess)
        let outputData: Data = try Data(
            contentsOf: URL(filePath: outputFilePath.string)
        )
        let output = try #require(
            String(data: outputData, encoding: .utf8)
        ).trimmingNewLineAndQuotes()
        #expect(echoResult.terminationStatus.isSuccess)
        #expect(output.contains("Hello Stdout"))
        #expect(output.contains("Hello Stderr"))
    }

    #if SubprocessFoundation
    @Test func testDataErrorOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x* 1>&2",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "cat 1>&2"]
        )
        #endif
        // Make sure we can read long text as Sequence
        let expected: Data = try Data(
            contentsOf: URL(filePath: theMysteriousIsland.string)
        )
        let catResult = try await _run(
            setup,
            input: .data(expected),
            output: .discarded,
            error: .data(limit: 2048 * 1024)
        )
        #expect(
            catResult.standardError == expected
        )
    }

    @Test func testDataErrorOutputExceedsLimit() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x* \(theMysteriousIsland.string) 1>&2",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "cat \(theMysteriousIsland.string) 1>&2"]
        )
        #endif

        await #expect(throws: SubprocessError.outputLimitExceeded(limit: 16)) {
            _ = try await _run(
                setup,
                input: .none,
                output: .discarded,
                error: .data(limit: 16)
            )
        }
    }
    #endif

    @Test func testStreamingErrorOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x* 1>&2",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "cat 1>&2"]
        )
        #endif
        let expected: Data = try Data(
            contentsOf: URL(filePath: theMysteriousIsland.string)
        )
        let result = try await _run(
            setup,
            input: .inputWriter,
            output: .discarded,
            error: .sequence
        ) { execution in
            async let buffer = {
                var _buffer = Data()
                for try await chunk in execution.standardError {
                    let currentChunk = chunk.withUnsafeBytes { Data($0) }
                    _buffer += currentChunk
                }
                return _buffer
            }()

            _ = try await execution.standardInputWriter.write(Array(expected))
            try await execution.standardInputWriter.finish()

            return try await buffer
        }
        #expect(result.terminationStatus.isSuccess)
        #expect(result.closureResult == expected)
    }

    @Test func stressTestWithLittleOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo x & echo y 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo x; echo y 1>&2;"]
        )
        #endif

        for _ in 0..<128 {
            let result = try await _run(
                setup,
                input: .none,
                output: .string(limit: 4),
                error: .string(limit: 4)
            )
            #expect(result.terminationStatus.isSuccess)
            #expect(result.standardOutput.trimmingNewLineAndQuotes() == "x")
            #expect(result.standardError.trimmingNewLineAndQuotes() == "y")
        }
    }

    @Test func stressTestWithLongOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo x & echo y 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo x; echo y 1>&2;"]
        )
        #endif

        for _ in 0..<128 {
            let result = try await _run(
                setup,
                input: .none,
                output: .string(limit: 4),
                error: .string(limit: 4)
            )
            #expect(result.terminationStatus.isSuccess)
            #expect(result.standardOutput.trimmingNewLineAndQuotes() == "x")
            #expect(result.standardError.trimmingNewLineAndQuotes() == "y")
        }
    }

    @Test func testInheritingOutputAndError() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo Standard Output Testing & echo Standard Error Testing 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo Standard Output Testing; echo Standard Error Testing 1>&2;"]
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .fileDescriptor(.standardOutput, closeAfterSpawningProcess: false),
            error: .fileDescriptor(.standardError, closeAfterSpawningProcess: false)
        )
        #expect(result.terminationStatus.isSuccess)
    }

    @Test func stressTestDiscardedOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: [
                "-Command",
                """
                $size = 1MB
                $data = New-Object byte[] $size
                [Console]::OpenStandardOutput().Write($data, 0, $data.Length)
                [Console]::OpenStandardError().Write($data, 0, $data.Length)
                """,
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: [
                "-c",
                "/bin/dd if=/dev/zero bs=\(1024*1024) count=1; /bin/dd >&2 if=/dev/zero bs=\(1024*1024) count=1;",
            ]
        )
        #endif
        let result = try await _run(setup, input: .none, output: .discarded, error: .discarded)
        #expect(result.terminationStatus.isSuccess)
    }

    #if !os(Windows)
    @Test func stressTestCapturingLargeStandardError() async throws {
        // Regression test for swiftlang/swift-subprocess#34.
        // A child blocked writing to a full stderr pipe while the parent
        // captured stderr unbounded, with stdout discarded and no input. The
        // hang was specific to the Unix capture path, so there's no Windows
        // variant (`testStringErrorOutput()` covers Windows large-stderr
        // capture). The volume exceeds the pipe buffer so the child actually
        // blocks on write if the capture ever stops draining, and the exact
        // byte count guards against a truncated capture.
        let lineCount = 16_384
        let lineWidth = 64 // 63 payload bytes + newline; 1 MiB total
        let payload = String(repeating: "x", count: lineWidth - 1)
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "yes '\(payload)' | head -n \(lineCount) 1>&2"]
        )
        let result = try await _run(
            setup,
            input: .none,
            output: .discarded,
            error: .string(limit: .max)
        )
        #expect(result.terminationStatus.isSuccess)
        #expect(result.standardError.utf8.count == lineCount * lineWidth)
    }
    #endif

    @Test func testCaptureEmptyOutputError() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", ""]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", ""]
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: .max),
            error: .string(limit: .max)
        )
        #expect(result.terminationStatus.isSuccess)
        #expect(result.standardOutput.trimmingNewLineAndQuotes() == "")
        #expect(result.standardError.trimmingNewLineAndQuotes() == "")
    }

    @Test func testCustomStreamingBufferSize() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                """
                @echo off
                echo one
                :loop
                timeout /t 1 >nul
                goto loop
                """,
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: [
                "-c",
                """
                echo one;
                while true; do sleep 1; done
                """,
            ]
        )
        #endif
        _ = try await _run(
            setup,
            input: .none,
            output: .sequence,
            error: .discarded,
        ) { execution in
            for try await line in execution.standardOutput.strings() {
                // If we use default buffer size this test will hang
                // because Subprocess is stuck on waiting 16k worth of
                // output when there are only 3.
                #expect(line.trimmingNewLineAndQuotes() == "one")
                // Kill the child process since it intentionally hang
                #if os(Windows)
                try execution.terminate(withExitCode: 0)
                #else
                try execution.send(signal: .terminate)
                #endif
            }
        }
    }

    @Test func testCombinedStringOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo Hello Stdout & echo Hello Stderr 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo Hello Stdout; echo Hello Stderr 1>&2"]
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 64),
            error: .combinedWithOutput
        )
        #expect(result.terminationStatus.isSuccess)
        let output = result.standardOutput
        #expect(output.contains("Hello Stdout"))
        #expect(output.contains("Hello Stderr"))
    }

    @Test func testCombinedBytesOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo Hello Stdout & echo Hello Stderr 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo Hello Stdout; echo Hello Stderr 1>&2"]
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .bytes(limit: 64),
            error: .combinedWithOutput
        )
        #expect(result.terminationStatus.isSuccess)
        #expect(
            result.standardOutput.contains(
                "Hello Stdout".byteArray(using: UTF8.self).unsafelyUnwrapped
            )
        )
        #expect(
            result.standardOutput.contains(
                "Hello Stderr".byteArray(using: UTF8.self).unsafelyUnwrapped
            )
        )
    }

    @Test func testCombinedFileDescriptorOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo Hello Stdout & echo Hello Stderr 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo Hello Stdout; echo Hello Stderr 1>&2"]
        )
        #endif

        let outputFilePath = FilePath(FileManager.default.temporaryDirectory._fileSystemPath)
            .appending("CombinedTest.out")
        defer {
            try? FileManager.default.removeItem(atPath: outputFilePath.string)
        }
        if FileManager.default.fileExists(atPath: outputFilePath.string) {
            try FileManager.default.removeItem(atPath: outputFilePath.string)
        }
        let outputFile: FileDescriptor = try .open(
            outputFilePath,
            .readWrite,
            options: .create,
            permissions: [.ownerReadWrite, .groupReadWrite]
        )
        let echoResult = try await outputFile.closeAfter {
            let echoResult = try await _run(
                setup,
                input: .none,
                output: .fileDescriptor(
                    outputFile,
                    closeAfterSpawningProcess: false
                ),
                error: .combinedWithOutput
            )
            #expect(echoResult.terminationStatus.isSuccess)
            return echoResult
        }
        let outputData: Data = try Data(
            contentsOf: URL(filePath: outputFilePath.string)
        )
        let output = try #require(
            String(data: outputData, encoding: .utf8)
        ).trimmingNewLineAndQuotes()
        #expect(echoResult.terminationStatus.isSuccess)
        #expect(output.contains("Hello Stdout"))
        #expect(output.contains("Hello Stderr"))
    }

    #if SubprocessFoundation
    @Test func testCombinedDataOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo Hello Stdout & echo Hello Stderr 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo Hello Stdout; echo Hello Stderr 1>&2"]
        )
        #endif
        let catResult = try await _run(
            setup,
            input: .none,
            output: .data(limit: 64),
            error: .combinedWithOutput
        )
        #expect(catResult.terminationStatus.isSuccess)
        #expect(
            catResult.standardOutput.contains("Hello Stdout".data(using: .utf8).unsafelyUnwrapped)
        )
        #expect(
            catResult.standardOutput.contains("Hello Stderr".data(using: .utf8).unsafelyUnwrapped)
        )
    }
    #endif // SubprocessFoundation

    @Test func testCombinedStreamingOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo Hello Stdout & echo Hello Stderr 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo Hello Stdout; echo Hello Stderr 1>&2"]
        )
        #endif

        _ = try await _run(
            setup,
            input: .none,
            output: .sequence,
            error: .combinedWithOutput
        ) { execution in
            var output: String = ""
            for try await line in execution.standardOutput.strings() {
                output += line
            }
            #expect(output.contains("Hello Stdout"))
            #expect(output.contains("Hello Stderr"))
        }
    }

    @Test func testStreamingBothStandardOutputAndError() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo Hello Stdout & echo Hello Stderr 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo Hello Stdout; echo Hello Stderr 1>&2"]
        )
        #endif

        _ = try await _run(
            setup,
            input: .none,
            output: .sequence,
            error: .sequence
        ) { execution in
            try await withThrowingTaskGroup { group in
                group.addTask {
                    var stdout: String = ""
                    for try await line in execution.standardOutput.strings() {
                        stdout += line
                    }
                    #expect(stdout.contains("Hello Stdout"))
                }

                group.addTask {
                    var stderr: String = ""
                    for try await line in execution.standardError.strings() {
                        stderr += line
                    }
                    #expect(stderr.contains("Hello Stderr"))
                }

                try await group.waitForAll()
            }
        }
    }
}

// MARK: - Unified run() Tests
extension SubprocessIntegrationTests {
    @Test func testBodyClosureReturnValue() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo hello"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/echo"),
            arguments: ["hello"]
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .discarded,
            error: .discarded
        ) { _ in
            return 42
        }
        #expect(result.terminationStatus.isSuccess)
        #expect(result.closureResult == 42)
    }

    @Test func testBodyClosureReturnsNoncopyableValue() async throws {
        // A move-only value returned from the body closure: this only compiles
        // if `run`'s `Result` (and `ExecutionResult.closureResult`) is `~Copyable`.
        struct MoveOnlyToken: ~Copyable, Sendable {
            let value: Int
        }
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo hello"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/echo"),
            arguments: ["hello"]
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .discarded,
            error: .discarded
        ) { _ in
            return MoveOnlyToken(value: 42)
        }
        // `result` is itself noncopyable (its ClosureResult is). Read the
        // copyable field first, then move the token out via the consuming
        // accessor (a non-`@frozen` type can't be partially consumed across
        // module boundaries).
        #expect(result.terminationStatus.isSuccess)
        let token = result.takeClosureResult()
        #expect(token.value == 42)
    }

    @Test func testBodyClosureReturnValueWithCapturedOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo hello"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/echo"),
            arguments: ["hello"]
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 64),
            error: .discarded
        ) { _ in
            return "closure-value"
        }
        #expect(result.terminationStatus.isSuccess)
        #expect(result.closureResult == "closure-value")
        let output = result.standardOutput
        #expect(output.contains("hello"))
    }

    @Test func testBodyClosureThrows() async throws {
        struct BodyError: Error, Equatable {}

        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo hello"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/echo"),
            arguments: ["hello"]
        )
        #endif
        await #expect(throws: BodyError.self) {
            let _: ExecutionResult<Void, DiscardedOutput, DiscardedOutput> = try await _run(
                setup,
                input: .none,
                output: .discarded,
                error: .discarded
            ) { _ in
                throw BodyError()
            }
        }
    }

    @Test func testBodyClosureThrowsWithInputWriter() async throws {
        // Regression test for the CustomWriteInput hang fix: when the body
        // throws, run() must still finish() the input writer so the child
        // process sees EOF on stdin and terminates. Otherwise this test hangs.
        struct BodyError: Error, Equatable {}

        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "findstr x*"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        await #expect(throws: BodyError.self) {
            let _: ExecutionResult<Void, DiscardedOutput, DiscardedOutput> = try await _run(
                setup,
                input: .inputWriter,
                output: .discarded,
                error: .discarded
            ) { _ in
                throw BodyError()
            }
        }
    }

    @Test func testStreamingOutputWithCapturedError() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo Hello Stdout & echo Hello Stderr 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo Hello Stdout; echo Hello Stderr 1>&2"]
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .sequence,
            error: .string(limit: 64)
        ) { execution in
            var collected = ""
            for try await line in execution.standardOutput.strings() {
                collected += line
            }
            return collected
        }
        #expect(result.terminationStatus.isSuccess)
        #expect(result.closureResult.contains("Hello Stdout"))
        let stderr = result.standardError
        #expect(stderr.contains("Hello Stderr"))
    }

    @Test func testStreamingErrorWithCapturedOutput() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "echo Hello Stdout & echo Hello Stderr 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo Hello Stdout; echo Hello Stderr 1>&2"]
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 64),
            error: .sequence
        ) { execution in
            var collected = ""
            for try await line in execution.standardError.strings() {
                collected += line
            }
            return collected
        }
        #expect(result.terminationStatus.isSuccess)
        #expect(result.closureResult.contains("Hello Stderr"))
        let stdout = result.standardOutput
        #expect(stdout.contains("Hello Stdout"))
    }

    @Test func testInputWriterWithoutExplicitFinish() async throws {
        // Verifies that run() finishes the input writer after the body returns
        // when the caller forgot to. Without this, the child never sees EOF on
        // stdin and this test hangs.
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "findstr x*"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif
        let result = try await _run(
            setup,
            input: .inputWriter,
            output: .string(limit: 64),
            error: .discarded
        ) { execution in
            _ = try await execution.standardInputWriter.write("hello\n")
            // Intentionally don't call finish(); run() should do it.
        }
        #expect(result.terminationStatus.isSuccess)
        let output = result.standardOutput
        #expect(output.contains("hello"))
    }
}

// MARK: - Cancellable IO Tests

// Regression tests for https://github.com/swiftlang/swift-subprocess/issues/256.
// Ensure Subprocess cancels IO when the child process exits

#if !os(Windows)
extension SubprocessIntegrationTests {
    @Test func testWeDoNotHangIfStandardInputRemainsOpenButProcessExits() async throws {
        // The shell forks a `sleep` grandchild that inherits stdin, then
        // the main shell reads one line and exits. The parent has 16 MB
        // queued for stdin which the grandchild never reads; the write
        // loop is therefore blocked on a full pipe with no reader making
        // forward progress.
        //
        // The subshell trick — duplicating stdin into fd 2 in the parent
        // shell, then mapping fd 2 back onto fd 0 in the subshell — is
        // necessary because POSIX requires backgrounded processes (`&`)
        // to have their stdin redirected to `/dev/null` unless explicitly
        // overridden. Without this dance, dash and other strict shells
        // would hand the grandchild `/dev/null` instead of the real stdin
        // pipe.
        let script = """
            exec 2>&-
            exec 2<&0
            ( exec 0<&2; exec 2>&-; exec sleep 12345678 ) &
            exec 2>&-
            read -r line
            echo "$line"
            echo "$!"
            exec >&-
            exit 0
            """
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", script]
        )

        var sleepPidToKill: pid_t = 0
        defer {
            if sleepPidToKill != 0 {
                kill(sleepPidToKill, SIGKILL)
            }
        }

        // "GO\n" plus 16 MB of filler. The first chunk is small enough to fit
        // in the pipe buffer; the filler is what wedges the writer.
        var input: [UInt8] = []
        input.append(contentsOf: "GO\n".utf8)
        input.append(contentsOf: Array(repeating: UInt8(0x42), count: 16 * 1024 * 1024))

        let result = try await _run(
            setup,
            input: .array(input),
            output: .sequence,
            error: .discarded
        ) { execution in
            var iterator = execution.standardOutput.strings().makeAsyncIterator()
            #expect(try await iterator.next() == "GO")
            let pidLine = try await iterator.next()
            return pidLine.flatMap { pid_t($0) } ?? 0
        }

        sleepPidToKill = result.closureResult
        #expect(sleepPidToKill != 0)
        #expect(result.terminationStatus == .exited(0))
    }

    @Test func testWeDoNotHangIfStandardOutputRemainsOpenButProcessExits() async throws {
        // The shell forks a `sleep` grandchild that inherits stdout. Stdin
        // and stderr are diverted to `/dev/null` so the grandchild only
        // holds stdout open. The main shell prints to both streams and
        // exits; the grandchild keeps the parent's stdout read end from
        // reaching EOF.
        //
        // The PID is sent on stderr so the call can capture it via
        // `.sequence`, while `.string(limit:)` is the mechanism that
        // would hang on stdout.
        let script = """
            ( exec sleep 12345678 ) </dev/null 2>/dev/null &
            echo "$!" >&2
            echo "GO"
            exit 0
            """
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", script]
        )

        var sleepPidToKill: pid_t = 0
        defer {
            if sleepPidToKill != 0 {
                kill(sleepPidToKill, SIGKILL)
            }
        }

        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 1024),
            error: .sequence
        ) { execution in
            var capturedPid: pid_t = 0
            for try await line in execution.standardError.strings() {
                if let pid = pid_t(line) {
                    capturedPid = pid
                }
            }
            return capturedPid
        }

        sleepPidToKill = result.closureResult
        #expect(sleepPidToKill != 0)
        #expect(result.terminationStatus == .exited(0))
        #expect(result.standardOutput.contains("GO"))
    }

    @Test func testWeDoNotHangIfStandardErrorRemainsOpenButProcessExits() async throws {
        // Mirror of the stdout test: the grandchild only inherits stderr,
        // and `.string(limit:)` on stderr blocks waiting for an EOF that
        // never arrives.
        let script = """
            ( exec sleep 12345678 ) </dev/null >/dev/null &
            echo "$!"
            echo "GO" >&2
            exit 0
            """
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", script]
        )

        var sleepPidToKill: pid_t = 0
        defer {
            if sleepPidToKill != 0 {
                kill(sleepPidToKill, SIGKILL)
            }
        }

        let result = try await _run(
            setup,
            input: .none,
            output: .sequence,
            error: .string(limit: 1024)
        ) { execution in
            var capturedPid: pid_t = 0
            for try await line in execution.standardOutput.strings() {
                if let pid = pid_t(line) {
                    capturedPid = pid
                }
            }
            return capturedPid
        }

        sleepPidToKill = result.closureResult
        #expect(sleepPidToKill != 0)
        #expect(result.terminationStatus == .exited(0))
        #expect(result.standardError.contains("GO"))
    }
}
#else
extension SubprocessIntegrationTests {
    // PowerShell snippet that spawns a long-sleeping grandchild via
    // `Start-Process -NoNewWindow -PassThru`. The `-NoNewWindow` switch
    // routes through .NET's `Process.Start` with `UseShellExecute=false`,
    // which always passes `bInheritHandles=TRUE` and copies PowerShell's
    // own std handles into `STARTUPINFO.hStd*`. The grandchild therefore
    // inherits the pipe handles Subprocess set up for PowerShell, and
    // those pipes stay open after PowerShell exits — the Win32 analog of
    // the POSIX `fork` and `exec` dance the Unix tests use.
    private static let spawnGrandchildSleep = """
        $proc = Start-Process -NoNewWindow -FilePath powershell.exe `
            -ArgumentList '-NoLogo','-NoProfile','-NonInteractive','-Command','Start-Sleep -Seconds 12345678' `
            -PassThru
        """

    private static func killGrandchild(_ pid: DWORD) {
        guard pid != 0 else { return }
        guard let handle = OpenProcess(DWORD(PROCESS_TERMINATE), false, pid) else {
            return
        }
        _ = TerminateProcess(handle, 1)
        CloseHandle(handle)
    }

    @Test func testWeDoNotHangIfStandardInputRemainsOpenButProcessExits() async throws {
        // PowerShell forks the sleeping grandchild (which inherits stdin),
        // reads one line, echoes the line plus the grandchild PID, then
        // exits. The parent has 16 MB queued for stdin which the grandchild
        // never reads; the write loop is therefore blocked on a full pipe
        // buffer with no reader making forward progress.
        let script = """
            $ErrorActionPreference = 'Stop'
            \(Self.spawnGrandchildSleep)
            $line = [Console]::In.ReadLine()
            Write-Output $line
            Write-Output $proc.Id
            exit 0
            """
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: ["-NoLogo", "-NoProfile", "-NonInteractive", "-Command", script]
        )

        var grandchildPidToKill: DWORD = 0
        defer { Self.killGrandchild(grandchildPidToKill) }

        // "GO\r\n" plus 16 MB of filler. The first chunk is small enough to
        // fit in the pipe buffer; the filler is what wedges the writer.
        var input: [UInt8] = []
        input.append(contentsOf: "GO\r\n".utf8)
        input.append(contentsOf: Array(repeating: UInt8(0x42), count: 16 * 1024 * 1024))

        let result = try await _run(
            setup,
            input: .array(input),
            output: .sequence,
            error: .discarded
        ) { execution in
            var iterator = execution.standardOutput.strings().makeAsyncIterator()
            #expect(try await iterator.next() == "GO")
            let pidLine = try await iterator.next()
            return pidLine.flatMap { DWORD($0) } ?? 0
        }

        grandchildPidToKill = result.closureResult
        #expect(grandchildPidToKill != 0)
        #expect(result.terminationStatus == .exited(0))
    }

    @Test func testWeDoNotHangIfStandardOutputRemainsOpenButProcessExits() async throws {
        // PowerShell forks the sleeping grandchild (which inherits stdout
        // since `Start-Process -NoNewWindow` copies the parent's std
        // handles), prints the PID on stderr so we can capture it via
        // `.sequence`, prints "GO" on stdout, and exits. The grandchild
        // keeps the stdout write end alive — `.string(limit:)` on stdout
        // is the call that would hang waiting for an EOF that never
        // arrives.
        let script = """
            $ErrorActionPreference = 'Stop'
            \(Self.spawnGrandchildSleep)
            [Console]::Error.WriteLine($proc.Id)
            Write-Output 'GO'
            exit 0
            """
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: ["-NoLogo", "-NoProfile", "-NonInteractive", "-Command", script]
        )

        var grandchildPidToKill: DWORD = 0
        defer { Self.killGrandchild(grandchildPidToKill) }

        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 1024),
            error: .sequence
        ) { execution in
            // The grandchild also inherits stderr, so the call can't
            // iterate to EOF here. Read until a line parses as a PID and
            // return — the I/O is cancelled once the child exits.
            var iterator = execution.standardError.strings().makeAsyncIterator()
            while let line = try await iterator.next() {
                if let pid = DWORD(line) {
                    return pid
                }
            }
            return DWORD(0)
        }

        grandchildPidToKill = result.closureResult
        #expect(grandchildPidToKill != 0)
        #expect(result.terminationStatus == .exited(0))
        #expect(result.standardOutput.contains("GO"))
    }

    @Test func testWeDoNotHangIfStandardErrorRemainsOpenButProcessExits() async throws {
        // Mirror of the stdout test: PowerShell prints the PID on stdout
        // (so we can capture it via `.sequence`) and "GO" on stderr, then
        // exits. The grandchild keeps the stderr write end alive —
        // `.string(limit:)` on stderr is the call that would hang.
        let script = """
            $ErrorActionPreference = 'Stop'
            \(Self.spawnGrandchildSleep)
            Write-Output $proc.Id
            [Console]::Error.WriteLine('GO')
            exit 0
            """
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: ["-NoLogo", "-NoProfile", "-NonInteractive", "-Command", script]
        )

        var grandchildPidToKill: DWORD = 0
        defer { Self.killGrandchild(grandchildPidToKill) }

        let result = try await _run(
            setup,
            input: .none,
            output: .sequence,
            error: .string(limit: 1024)
        ) { execution in
            var iterator = execution.standardOutput.strings().makeAsyncIterator()
            while let line = try await iterator.next() {
                if let pid = DWORD(line) {
                    return pid
                }
            }
            return DWORD(0)
        }

        grandchildPidToKill = result.closureResult
        #expect(grandchildPidToKill != 0)
        #expect(result.terminationStatus == .exited(0))
        #expect(result.standardError.contains("GO"))
    }
}
#endif // !os(Windows)

// MARK: - Spawn retry tests
#if !os(Windows)
extension SubprocessIntegrationTests {
    @Test func retriesUntilSuccess() async throws {
        let counter = CallCounter()
        let failuresBeforeSuccess = 3
        let configuration = Configuration(executable: .name("true"))

        let outcome = try await configuration.runSpawnAttemptsRetryingTransientFailure {
            () async throws(SubprocessError) -> FakeSpawnOutcome in
            let attempt = counter.increment()
            return attempt <= failuresBeforeSuccess ? .transientFailure : .success
        } shouldRetryTransientFailure: { outcome in
            outcome == .transientFailure
        }

        #expect(outcome == .success)
        #expect(counter.count == failuresBeforeSuccess + 1)
    }

    @Test func surfacesFailureAtCap() async throws {
        let counter = CallCounter()
        let configuration = Configuration(executable: .name("true"))

        let outcome = try await configuration.runSpawnAttemptsRetryingTransientFailure {
            () async throws(SubprocessError) -> FakeSpawnOutcome in
            counter.increment()
            return .transientFailure
        } shouldRetryTransientFailure: { outcome in
            outcome == .transientFailure
        }

        #expect(outcome == .transientFailure)
        #expect(counter.count == 6 /* Configuration.maxSpawnAttempts */)
    }

    @Test func noRetryWhenNotTransient() async throws {
        let counter = CallCounter()
        let configuration = Configuration(executable: .name("true"))

        let outcome = try await configuration.runSpawnAttemptsRetryingTransientFailure {
            () async throws(SubprocessError) -> FakeSpawnOutcome in
            counter.increment()
            return .success
        } shouldRetryTransientFailure: { outcome in
            outcome == .transientFailure
        }

        #expect(outcome == .success)
        #expect(counter.count == 1)
    }

    @Test func cancellationStopsRetrying() async throws {
        let counter = CallCounter()
        let configuration = Configuration(executable: .name("true"))

        // No `await` between creating the task and cancelling it, so the task
        // body cannot start until this function suspends at `task.value`, by
        // which point cancellation is already requested. The first backoff
        // therefore throws `CancellationError`, which the driver turns into
        // the pending outcome rather than propagating.
        let task = Task {
            try await configuration.runSpawnAttemptsRetryingTransientFailure {
                () async throws(SubprocessError) -> FakeSpawnOutcome in
                counter.increment()
                return .transientFailure
            } shouldRetryTransientFailure: { outcome in
                outcome == .transientFailure
            }
        }
        task.cancel()

        let outcome = try await task.value
        #expect(outcome == .transientFailure)
        #expect(counter.count < 6 /* Configuration.maxSpawnAttempts */)
    }
}
#endif // !os(Windows)

// MARK: - Other Tests
extension SubprocessIntegrationTests {
    @Test func testTerminateProcess() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: ["-Command", "Start-Sleep -Seconds 9999"]
        )
        #else
        let setup = TestSetup(
            executable: .name("tail"),
            arguments: ["-f", "/dev/null"]
        )
        #endif
        let stuckResult = try await _run(
            // This will intentionally hang
            setup,
            input: .none,
            output: .discarded,
            error: .discarded
        ) { subprocess in
            // Make sure we can send signals to terminate the process
            #if os(Windows)
            try subprocess.terminate(withExitCode: 99)
            #else
            try subprocess.send(signal: .terminate)
            #endif
        }

        #if os(Windows)
        guard case .exited(let exitCode) = stuckResult.terminationStatus else {
            Issue.record("Wrong termination status reported: \(stuckResult.terminationStatus)")
            return
        }
        #expect(exitCode == 99)
        #else
        guard case .signaled(let exception) = stuckResult.terminationStatus else {
            Issue.record("Wrong termination status reported: \(stuckResult.terminationStatus)")
            return
        }
        #expect(exception == Signal.terminate.rawValue)
        #endif
    }

    @Test func testStringSequence() async throws {
        typealias TestCase = (value: String, count: Int, newLine: String)
        enum TestCaseSize: CaseIterable {
            case large // (1.0 ~ 2.0) * buffer size
            case medium // (0.2 ~ 1.0) * buffer size
            case small // Less than 16 characters
        }

        let newLineCharacters: [[UInt8]] = [
            [0x0A], // Line feed
            [0x0B], // Vertical tab
            [0x0C], // Form feed
            [0x0D], // Carriage return
            [0x0D, 0x0A], // Carriage return + Line feed
            [0xC2, 0x85], // New line
            [0xE2, 0x80, 0xA8], // Line Separator
            [0xE2, 0x80, 0xA9], // Paragraph separator
        ]

        // Generate test cases
        func generateString(size: TestCaseSize) -> [UInt8] {
            // Basic Latin has the range U+0020 ... U+007E
            let range: ClosedRange<UInt8> = 0x20...0x7E

            let length: Int
            switch size {
            case .large:
                length = Int(Double.random(in: 1.0..<2.0) * Double(systemPageSize)) + 1
            case .medium:
                length = Int(Double.random(in: 0.2..<1.0) * Double(systemPageSize)) + 1
            case .small:
                length = Int.random(in: 1..<16)
            }

            var buffer: [UInt8] = Array(repeating: 0, count: length)
            for index in 0..<length {
                buffer[index] = UInt8.random(in: range)
            }
            // Buffer cannot be empty or a line with a \r ending followed by an empty one with a \n ending would be indistinguishable.
            // This matters for any line ending sequences where one line ending sequence is the prefix of another. \r and \r\n are the
            // only two which meet this criteria.
            precondition(!buffer.isEmpty)
            return buffer
        }

        // Generate at least 2 long lines that is longer than buffer size
        func generateTestCases(count: Int) throws -> [TestCase] {
            var targetSizes: [TestCaseSize] = TestCaseSize.allCases.flatMap {
                Array(repeating: $0, count: count / 3)
            }
            // Fill the remainder
            let remaining = count - targetSizes.count
            let rest = TestCaseSize.allCases.shuffled().prefix(remaining)
            targetSizes.append(contentsOf: rest)
            // Do a final shuffle to achieve random order
            targetSizes.shuffle()
            // Now generate test cases based on sizes
            var testCases: [TestCase] = []
            for size in targetSizes {
                let components = generateString(size: size)
                // Choose a random new line
                let newLine = try #require(newLineCharacters.randomElement())
                let string = String(decoding: components + newLine, as: UTF8.self)
                testCases.append(
                    (
                        value: string,
                        count: components.count + newLine.count,
                        newLine: String(decoding: newLine, as: UTF8.self)
                    ))
            }
            return testCases
        }

        func writeTestCasesToFile(_ testCases: [TestCase], at url: URL) throws {
            #if canImport(Darwin)
            FileManager.default.createFile(atPath: url.path(), contents: nil, attributes: nil)
            let fileHadle = try FileHandle(forWritingTo: url)
            for testCase in testCases {
                fileHadle.write(Data(testCase.value.utf8))
            }
            try fileHadle.close()
            #else
            var result = ""
            for testCase in testCases {
                result += testCase.value
            }
            try result.write(to: url, atomically: true, encoding: .utf8)
            #endif
        }

        let testCaseCount = 60
        let testFilePath = URL.temporaryDirectory.appending(path: "NewLines-\(UUID().uuidString).txt")
        if FileManager.default.fileExists(atPath: testFilePath.path()) {
            try FileManager.default.removeItem(at: testFilePath)
        }
        let testCases = try generateTestCases(count: testCaseCount)
        try writeTestCasesToFile(testCases, at: testFilePath)

        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: [
                "/c",
                "findstr x* \(testFilePath._fileSystemPath)",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: [testFilePath._fileSystemPath]
        )
        #endif

        _ = try await _run(
            setup,
            input: .none,
            output: .sequence,
            error: .discarded
        ) { execution in
            var index = 0
            for try await line in execution.standardOutput.strings(as: UTF8.self) {
                defer { index += 1 }
                try #require(index < testCases.count, "Received more lines than expected")
                #expect(
                    line == testCases[index].value.trimmingCharacters(in: .newlines),
                    """
                    Found mismatching line at index \(index)
                    Expected: [\(testCases[index].value)]
                      Actual: [\(line)]
                    Line Ending \(Array(testCases[index].newLine.utf8))
                    """
                )
            }
        }
        try FileManager.default.removeItem(at: testFilePath)
    }

    #if SubprocessFoundation
    @Test(.disabled(if: isAndroid, "tee: /dev/stderr: Permission denied")) func testCaptureLongStandardOutputAndError() async throws {
        let string = String(repeating: "X", count: 100_000)
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: [
                "-Command",
                "while (($c = [Console]::In.Read()) -ne -1) { [Console]::Out.Write([char]$c); [Console]::Error.Write([char]$c); [Console]::Out.Flush(); [Console]::Error.Flush() }",
            ]
        )
        #else
        let setup = TestSetup(
            executable: .name("tee"),
            arguments: ["/dev/stderr"]
        )
        #endif
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    let r = try await _run(
                        setup,
                        input: .string(string),
                        output: .data(limit: .max),
                        error: .data(limit: .max)
                    )
                    #expect(r.terminationStatus == .exited(0))
                    #expect(r.standardOutput.count == 100_000, "Standard output actual \(r.standardOutput.count)")
                    #expect(r.standardError.count == 100_000, "Standard error actual \(r.standardError.count)")
                }
                try await group.next()
            }
            try await group.waitForAll()
        }
    }
    #endif

    @Test func stressTestCancelProcessVeryEarlyOn() async throws {

        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: ["-Command", "Start-Sleep -Seconds 9999"]
        )
        #else
        let setup = TestSetup(
            executable: .name("tail"),
            arguments: ["-f", "/dev/null"]
        )
        #endif
        for i in 0..<100 {
            let terminationStatus = try await withThrowingTaskGroup(
                of: TerminationStatus?.self,
                returning: TerminationStatus.self
            ) { group in
                group.addTask {
                    var platformOptions = PlatformOptions()
                    platformOptions.teardownSequence = []

                    return try await _run(
                        setup,
                        platformOptions: platformOptions,
                        input: .none,
                        output: .discarded,
                        error: .discarded
                    ).terminationStatus
                }
                group.addTask {
                    let waitNS = UInt64.random(in: 0..<10_000_000)
                    try? await Task.sleep(nanoseconds: waitNS)
                    return nil
                }

                while let result = try await group.next() {
                    if let result = result {
                        return result
                    } else {
                        group.cancelAll()
                    }
                }
                preconditionFailure("this should be impossible, task should've returned a result")
            }
            #if !os(Windows)
            #expect(
                terminationStatus == .signaled(SIGKILL) || terminationStatus == .exited(SIGKILL),
                "iteration \(i)"
            )
            #endif
        }
    }

    @Test func testExitCode() async throws {
        for exitCode in UInt8.min..<UInt8.max {
            #if os(Windows)
            let setup = TestSetup(
                executable: .name("cmd.exe"),
                arguments: ["/c", "exit \(exitCode)"]
            )
            #else
            let setup = TestSetup(
                executable: .path("/bin/sh"),
                arguments: ["-c", "exit \(exitCode)"]
            )
            #endif

            let result = try await _run(setup, input: .none, output: .discarded, error: .discarded)
            #expect(result.terminationStatus == .exited(TerminationStatus.Code(exitCode)))
        }
    }

    @Test func testInteractiveShell() async throws {
        enum OutputCaptureState {
            case standardOutputCaptured(String)
            case standardErrorCaptured(String)
        }

        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/Q", "/D"],
            environment: .inherit.updating(["PROMPT": "\"\""])
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: []
        )
        #endif

        let result = try await _run(setup, input: .inputWriter, output: .sequence, error: .sequence) { execution in
            return try await withThrowingTaskGroup(of: OutputCaptureState?.self) { group in
                group.addTask {
                    #if os(Windows)
                    _ = try await execution.standardInputWriter.write("echo off\n")
                    #endif
                    _ = try await execution.standardInputWriter.write("echo hello stdout\n")
                    _ = try await execution.standardInputWriter.write("echo >&2 hello stderr\n")
                    _ = try await execution.standardInputWriter.write("exit 0\n")
                    try await execution.standardInputWriter.finish()
                    return nil
                }
                group.addTask {
                    var result = ""
                    for try await line in execution.standardOutput.strings() {
                        result += line
                    }
                    return .standardOutputCaptured(result.trimmingNewLineAndQuotes())
                }
                group.addTask {
                    var result = ""
                    for try await line in execution.standardError.strings() {
                        result += line
                    }
                    return .standardErrorCaptured(result.trimmingNewLineAndQuotes())
                }

                var output: String = ""
                var error: String = ""
                while let state = try await group.next() {
                    switch state {
                    case .some(.standardOutputCaptured(let string)):
                        output = string
                    case .some(.standardErrorCaptured(let string)):
                        error = string
                    case .none:
                        continue
                    }
                }

                return (output: output, error: error)
            }
        }

        #expect(result.terminationStatus.isSuccess)
        #if os(Windows)
        // cmd.exe interactive mode prints more info
        #expect(result.closureResult.output.contains("hello stdout"))
        #else
        #expect(result.closureResult.output == "hello stdout")
        #endif
        #expect(result.closureResult.error == "hello stderr")
    }

    @Test func testSubprocessPipeChain() async throws {
        struct Pipe: @unchecked Sendable {
            #if os(Windows)
            let readEnd: HANDLE
            let writeEnd: HANDLE
            #else
            let readEnd: FileDescriptor
            let writeEnd: FileDescriptor
            #endif
        }

        // This is NOT the final piping API that we want
        // This test only makes sure it's possible to create
        // a chain of subprocess
        #if os(Windows)
        // On Windows we need to set inheritability of each end
        // differently for each process
        var readHandle: HANDLE? = nil
        var writeHandle: HANDLE? = nil
        guard CreatePipe(&readHandle, &writeHandle, nil, 0),
            readHandle != INVALID_HANDLE_VALUE,
            writeHandle != INVALID_HANDLE_VALUE,
            let readHandle: HANDLE = readHandle,
            let writeHandle: HANDLE = writeHandle
        else {
            throw SubprocessError.asyncIOFailed(
                reason: "Failed to create pipe",
                underlyingError: SubprocessError.WindowsError(win32Error: GetLastError())
            )
        }
        SetHandleInformation(readHandle, HANDLE_FLAG_INHERIT, 0)
        SetHandleInformation(writeHandle, HANDLE_FLAG_INHERIT, 0)
        let pipe = Pipe(readEnd: readHandle, writeEnd: writeHandle)
        #else
        let _pipe = try FileDescriptor.pipe()
        let pipe: Pipe = Pipe(readEnd: _pipe.readEnd, writeEnd: _pipe.writeEnd)
        #endif
        try await withThrowingTaskGroup { group in
            group.addTask {
                #if os(Windows)
                let setup = TestSetup(
                    executable: .name("cmd.exe"),
                    arguments: ["/c", "echo apple"]
                )
                // Set write handle to be inheritable only
                var writeEndHandle: HANDLE? = nil
                guard
                    DuplicateHandle(
                        GetCurrentProcess(),
                        pipe.writeEnd,
                        GetCurrentProcess(),
                        &writeEndHandle,
                        0, true, DWORD(DUPLICATE_SAME_ACCESS)
                    )
                else {
                    throw SubprocessError.asyncIOFailed(
                        reason: "Failed to create pipe",
                        underlyingError: SubprocessError.WindowsError(win32Error: GetLastError())
                    )
                }
                guard let writeEndHandle else {
                    throw SubprocessError.asyncIOFailed(
                        reason: "Failed to create pipe",
                        underlyingError: SubprocessError.WindowsError(win32Error: GetLastError())
                    )
                }
                CloseHandle(pipe.writeEnd) // No longer need the original
                // Allow Subprocess to inherit writeEnd
                SetHandleInformation(writeEndHandle, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT)
                let writeEndFd = _open_osfhandle(
                    intptr_t(bitPattern: writeEndHandle),
                    FileDescriptor.AccessMode.writeOnly.rawValue
                )
                let writeEnd = FileDescriptor(rawValue: writeEndFd)
                #else
                let setup = TestSetup(
                    executable: .path("/bin/sh"),
                    arguments: ["-c", "echo apple"]
                )
                let writeEnd = pipe.writeEnd
                #endif
                _ = try await _run(
                    setup,
                    input: .none,
                    output: .fileDescriptor(
                        writeEnd,
                        closeAfterSpawningProcess: true
                    ),
                    error: .discarded
                )
            }
            group.addTask {
                #if os(Windows)
                let setup = TestSetup(
                    executable: .name("powershell.exe"),
                    arguments: ["-Command", "[Console]::In.ReadToEnd().ToUpper()"]
                )
                // Set read handle to be inheritable only
                var readEndHandle: HANDLE? = nil
                guard
                    DuplicateHandle(
                        GetCurrentProcess(),
                        pipe.readEnd,
                        GetCurrentProcess(),
                        &readEndHandle,
                        0, true, DWORD(DUPLICATE_SAME_ACCESS)
                    )
                else {
                    throw SubprocessError.asyncIOFailed(
                        reason: "Failed to create pipe",
                        underlyingError: SubprocessError.WindowsError(win32Error: GetLastError())
                    )
                }
                guard let readEndHandle else {
                    throw SubprocessError.asyncIOFailed(
                        reason: "Failed to create pipe",
                        underlyingError: SubprocessError.WindowsError(win32Error: GetLastError())
                    )
                }
                CloseHandle(pipe.readEnd) // No longer need the original
                // Allow Subprocess to inherit writeEnd
                SetHandleInformation(readEndHandle, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT)
                let readEndFd = _open_osfhandle(
                    intptr_t(bitPattern: readEndHandle),
                    FileDescriptor.AccessMode.writeOnly.rawValue
                )
                let readEnd = FileDescriptor(rawValue: readEndFd)
                #else
                let setup = TestSetup(
                    executable: .name("tr"),
                    arguments: ["[:lower:]", "[:upper:]"]
                )
                let readEnd = pipe.readEnd
                #endif
                let result = try await _run(
                    setup,
                    input: .fileDescriptor(readEnd, closeAfterSpawningProcess: true),
                    output: .string(limit: 32),
                    error: .discarded
                )

                #expect(result.terminationStatus.isSuccess)
                #expect(result.standardOutput.trimmingNewLineAndQuotes() == "APPLE")
            }

            try await group.waitForAll()
        }
    }

    @Test func testStringSequencePreserveEmptyLine() async throws {
        #if os(Windows)
        enum Separator: String, CaseIterable {
            case lineFeed = "[char]0x000A"
            case verticalTab = "[char]0x000B"
            case formFeed = "[char]0x000C"
            case carriageReturn = "[char]0x000D"
            case carriageReturnAndLineFeed = "[char]0x000D+[char]0x000A"
            case nextLine = "[char]0x0085"
            case lineSeparator = "[char]0x2028"
            case paragraphSeparator = "[char]0x2029"
        }
        #else
        enum Separator: String, CaseIterable {
            case lineFeed = "\n"
            case verticalTab = "\u{000B}"
            case formFeed = "\u{000C}"
            case carriageReturn = "\r"
            case carriageReturnAndLineFeed = "\r\n"
            case nextLine = "\u{0085}"
            case lineSeparator = "\u{2028}"
            case paragraphSeparator = "\u{2029}"
        }
        #endif

        for delimiter in Separator.allCases {
            var string = ""
            #if os(Windows)
            var segments: [String] = []
            for index in 1..<5 {
                var characters = ["\"\(index)\""]
                for _ in 0..<index {
                    characters.append(delimiter.rawValue)
                }
                segments.append(characters.joined(separator: "+"))
            }
            string = segments.joined(separator: "+")

            let setup = TestSetup(
                executable: .name("powershell.exe"),
                arguments: ["/c", "[Console]::Write(\(string))"]
            )
            #else
            for index in 1..<5 {
                string += "\(index)"
                string += String(
                    repeating: Character(delimiter.rawValue),
                    count: index
                )
            }

            let setup = TestSetup(
                executable: .path("/bin/sh"),
                arguments: [
                    "-c", "printf %s '\(string)'",
                ]
            )
            #endif

            _ = try await _run(setup, input: .none, output: .sequence, error: .discarded) { execution in
                var output: [String] = []
                for try await line in execution.standardOutput.strings(separatedBy: .lineBreaks) {
                    output.append(line)
                }

                #expect(output == ["1", "2", "", "3", "", "", "4", "", "", ""])
            }
        }
    }

    @Test func testStringSequenceNoNewLines() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "<nul set /p=x & <nul set /p=y 1>&2"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "/bin/echo -n x; /bin/echo >&2 -n y"]
        )
        #endif
        _ = try await _run(setup, input: .inputWriter, output: .sequence, error: .sequence) { execution in
            try await withThrowingTaskGroup { group in
                group.addTask {
                    try await execution.standardInputWriter.finish()
                }

                group.addTask {
                    var result = ""
                    for try await line in execution.standardOutput.strings() {
                        result += line
                    }
                    #expect(result.trimmingCharacters(in: .whitespaces) == "x")
                }

                group.addTask {
                    var result = ""
                    for try await line in execution.standardError.strings() {
                        result += line
                    }
                    #expect(result.trimmingCharacters(in: .whitespaces) == "y")
                }
                try await group.waitForAll()
            }
        }
    }

    @Test func testStringSequenceSingleScalarSeparator() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: [
                "-Command",
                """
                [Console]::Write(`
                    "1" + [char]0 +`
                    "2" + [char]0 + [char]0 +`
                    "3" + [char]0 + [char]0 + [char]0 +`
                    "4" + [char]0 + [char]0 + [char]0 + [char]0)
                """,
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: [
                "-c", "printf '1\\0002\\000\\0003\\000\\000\\0004\\000\\000\\000\\000'",
            ]
        )
        #endif
        _ = try await _run(setup, input: .none, output: .sequence, error: .discarded) { execution in
            var output: [String] = []
            for try await line in execution.standardOutput.strings(separatedBy: .unicodeScalarSequence(["\0"])) {
                output.append(line)
            }

            #expect(output == ["1", "2", "", "3", "", "", "4", "", "", ""])
        }
    }

    @Test func testStringSequenceMultipleScalarsSeparator() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: [
                "-Command",
                """
                [Console]::Write("1?:2?:?:3?:?:?:4?:?:?:?:")
                """,
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: [
                "-c", "printf '1?:2?:?:3?:?:?:4?:?:?:?:'",
            ]
        )
        #endif
        _ = try await _run(setup, input: .none, output: .sequence, error: .discarded) { execution in
            var output: [String] = []
            for try await line in execution.standardOutput.strings(separatedBy: .unicodeScalarSequence(["?", ":"])) {
                output.append(line)
            }

            #expect(output == ["1", "2", "", "3", "", "", "4", "", "", ""])
        }
    }

    @Test func testStringSequenceUnicodeScalarsSeparatorMultiByte() async throws {
        // U+2022 BULLET = E2 80 A2 in UTF-8
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: [
                "-NoProfile",
                "-Command",
                """
                [Console]::OutputEncoding = [System.Text.Encoding]::UTF8;
                [Console]::OpenStandardOutput().Write([byte[]](0x61, 0xe2, 0x80, 0xa2, 0x62, 0xe2, 0x80, 0xa2, 0x63), 0, 9)
                """,
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: [
                "-c", "printf 'a\\342\\200\\242b\\342\\200\\242c'",
            ]
        )
        #endif
        _ = try await _run(setup, input: .none, output: .sequence, error: .discarded) { execution in
            var output: [String] = []
            for try await line in execution.standardOutput.strings(separatedBy: .unicodeScalarSequence(["\u{2022}"])) {
                output.append(line)
            }

            #expect(output == ["a", "b", "c"])
        }
    }

    @Test func testStringSequenceUnicodeScalarsSeparatorPreservesMultiByteContent() async throws {
        // Split on pipe, but content contains multi-byte Unicode characters
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: [
                "-NoProfile",
                "-Command",
                """
                [Console]::OutputEncoding = [System.Text.Encoding]::UTF8;
                $b=[byte[]](0x63,0x61,0x66,0xc3,0xa9,0x7c,0x6e,0x61,0xc3,0xaf,0x76,0x65,0x7c,0x72,0xc3,0xa9,0x73,0x75,0x6d,0xc3,0xa9);
                [Console]::OpenStandardOutput().Write($b, 0, $b.Length)
                """,
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: [
                "-c", "printf 'caf\\303\\251|na\\303\\257ve|r\\303\\251sum\\303\\251'",
            ]
        )
        #endif
        _ = try await _run(setup, input: .none, output: .sequence, error: .discarded) { execution in
            var output: [String] = []
            for try await line in execution.standardOutput.strings(separatedBy: .unicodeScalarSequence(["|"])) {
                output.append(line)
            }

            #expect(output == ["caf\u{00E9}", "na\u{00EF}ve", "r\u{00E9}sum\u{00E9}"])
        }
    }

    @Test func testStringSequenceUnicodeScalarsSeparatorLeadingAndTrailing() async throws {
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: [
                "-Command",
                """
                [Console]::Write("|1|2|3|")
                """,
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: [
                "-c", "printf '|1|2|3|'",
            ]
        )
        #endif
        _ = try await _run(setup, input: .none, output: .sequence, error: .discarded) { execution in
            var output: [String] = []
            for try await line in execution.standardOutput.strings(
                separatedBy: .unicodeScalarSequence(["|"])
            ) {
                output.append(line)
            }

            #expect(output == ["", "1", "2", "3"])
        }
    }

    @Test func testStringSequenceUTF16CodeUnitSplitAcrossReads() async throws {
        // "hi\nx" in UTF-16LE, then one stray byte. A pause makes the first read end
        // partway through the "i" code unit.
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: [
                "-NoProfile",
                "-Command",
                """
                $out = [Console]::OpenStandardOutput();
                [byte[]]$first = @(0x68, 0x00, 0x69);
                $out.Write($first, 0, $first.Length); $out.Flush();
                Start-Sleep -Milliseconds 300;
                [byte[]]$rest = @(0x00, 0x0A, 0x00, 0x78, 0x00, 0x79);
                $out.Write($rest, 0, $rest.Length); $out.Flush()
                """,
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: [
                "-c", "printf 'h\\000i'; sleep 0.3; printf '\\000\\n\\000x\\000y'",
            ]
        )
        #endif
        _ = try await _run(setup, input: .none, output: .sequence, error: .discarded) { execution in
            var output: [String] = []
            for try await line in execution.standardOutput.strings(as: UTF16.self) {
                output.append(line)
            }
            #expect(output == ["hi", "x\u{FFFD}"])
        }
    }

    @Test func testStringSequenceLineBreaksPreservesMultiByteCharacters() async throws {
        // These multi-byte characters shares the same prefix as newLine and paragraphSeparator
        // "100°C\n32—x\n€5"
        // ° = U+00B0 = 0xC2 0xB0       →  \302\260
        // — = U+2014 = 0xE2 0x80 0x94  →  \342\200\224
        // € = U+20AC = 0xE2 0x82 0xAC  →  \342\202\254
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: [
                "-NoProfile",
                "-Command",
                """
                [Console]::OutputEncoding = [System.Text.Encoding]::UTF8;
                [byte[]]$b = @(
                    0x31, 0x30, 0x30,             # 100
                    0xC2, 0xB0,                   # ° (U+00B0, UTF-8)
                    0x43,                         # C
                    0x0A,                         # \n
                    0x33, 0x32,                   # 32
                    0xE2, 0x80, 0x94,             # — (U+2014, UTF-8)
                    0x78,                         # x
                    0x0A,                         # \n
                    0xE2, 0x82, 0xAC,             # € (U+20AC, UTF-8)
                    0x35                          # 5
                )
                [Console]::OpenStandardOutput().Write($b, 0, $b.Length)
                """,
            ]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: [
                "-c", "printf '100\\302\\260C\\n32\\342\\200\\224x\\n\\342\\202\\2545'",
            ]
        )
        #endif

        _ = try await _run(setup, input: .none, output: .sequence, error: .sequence) { execution in
            var output: [String] = []
            for try await line in execution.standardOutput.strings() {
                output.append(line)
            }
            #expect(output == ["100°C", "32—x", "€5"])
        }
    }

    @Test func testSubprocessTearsdownChildProcessWhenBodyThrows() async throws {
        struct MyError: Swift.Error {}

        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: ["-Command", "Start-Sleep -Seconds 9999"]
        )
        #else
        let setup = TestSetup(
            executable: .name("tail"),
            arguments: ["-f", "/dev/null"]
        )
        #endif
        await #expect(throws: MyError.self) {
            _ = try await _run(
                setup,
                input: .none,
                output: .discarded,
                error: .discarded
            ) { execution in
                throw MyError()
            }
        }
    }
}

// MARK: - Streaming, Identity, and Input File Descriptor Tests
extension SubprocessIntegrationTests {
    @Test func testStreamingInputAndOutput() async throws {
        // Stream input and output through one live process concurrently: a
        // writer task feeds lines into standard input while a reader task reads
        // the echoes back, in separate tasks (as in `testInteractiveShell`) so
        // neither blocks the other.
        #if os(Windows)
        // A PowerShell loop that echoes each stdin line back and flushes so the
        // reader sees it promptly.
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: [
                "-NoProfile",
                "-Command",
                "while (($line = [Console]::In.ReadLine()) -ne $null) { [Console]::Out.WriteLine($line); [Console]::Out.Flush() }",
            ]
        )
        #else
        // `cat -u` echoes each line unbuffered, so the reader sees lines as they
        // stream rather than only when the child exits.
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: ["-u"]
        )
        #endif

        let lines = (0..<50).map { "line-\($0)" }
        let result = try await _run(
            setup,
            input: .inputWriter,
            output: .sequence,
            error: .discarded
        ) { execution in
            return try await withThrowingTaskGroup(of: [String].self) { group in
                // Writer: stream every line, then close stdin so the child exits.
                group.addTask {
                    for line in lines {
                        _ = try await execution.standardInputWriter.write("\(line)\n")
                    }
                    try await execution.standardInputWriter.finish()
                    return []
                }
                // Reader: collect the echoes concurrently until EOF.
                group.addTask {
                    var received: [String] = []
                    for try await line in execution.standardOutput.strings() {
                        let trimmed = line.trimmingNewLineAndQuotes()
                        if !trimmed.isEmpty {
                            received.append(trimmed)
                        }
                    }
                    return received
                }
                var received: [String] = []
                for try await partial in group where !partial.isEmpty {
                    received = partial
                }
                return received
            }
        }
        #expect(result.terminationStatus.isSuccess)
        #expect(result.closureResult == lines)
    }

    @Test func testReadProcessIdentifier() async throws {
        // The child reports its own process identifier. It must match the
        // identifier Subprocess hands us via `execution.processIdentifier`.
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: ["-NoProfile", "-Command", "Write-Output $PID"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "echo $$"]
        )
        #endif
        let result = try await _run(
            setup,
            input: .none,
            output: .string(limit: 32),
            error: .discarded
        ) { execution in
            return execution.processIdentifier.value
        }
        #expect(result.terminationStatus.isSuccess)
        let reportedPid = result.standardOutput.trimmingNewLineAndQuotes()
        #expect("\(result.closureResult)" == reportedPid)
    }

    @Test func testInputFromUnownedFileDescriptor() async throws {
        // `closeAfterSpawningProcess: false` means the parent keeps ownership of
        // the descriptor. The existing file-descriptor input tests all pass
        // `true`, so this pins down the unowned case: after the run, the parent
        // must still be able to close the descriptor itself.
        let content = randomString(length: 64)
        let fileURL = URL.temporaryDirectory
            .appendingPathComponent("UnownedFDInput-\(UUID().uuidString).txt")
        try content.write(to: fileURL, atomically: true, encoding: .utf8)
        defer {
            try? FileManager.default.removeItem(at: fileURL)
        }
        let inputFD: FileDescriptor = try .open(
            FilePath(fileURL._fileSystemPath),
            .readOnly
        )

        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "findstr x*"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/cat"),
            arguments: []
        )
        #endif

        let result = try await _run(
            setup,
            input: .fileDescriptor(inputFD, closeAfterSpawningProcess: false),
            output: .string(limit: 256),
            error: .discarded
        )
        #expect(result.terminationStatus.isSuccess)
        #expect(result.standardOutput.trimmingNewLineAndQuotes() == content)
        // The parent retained ownership, so closing here must succeed. If
        // Subprocess had wrongly closed it, this might throw `.badFileDescriptor`.
        try inputFD.close()
    }

    #if SubprocessFoundation
    @Test func testProcessExitsBeforeInputComplete() async throws {
        // An input source that never yields and never finishes, paired with a
        // child that exits immediately.
        let neverEndingInput = AsyncStream<Data> { _ in
            // Never yield, never finish.
        }
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "exit 0"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "exit 0"]
        )
        #endif
        let result = try await _run(
            setup,
            input: .sequence(neverEndingInput),
            output: .discarded,
            error: .discarded
        )
        #expect(result.terminationStatus == .exited(0))
    }
    #endif // SubprocessFoundation

    @Test(.timeLimit(.minutes(1)))
    func testInputCancelledAfterProcessExitsReportsTerminationStatus() async throws {
        // `run` cancels the input when the child exits. An input that throws
        // `CancellationError` in response must not hide the exit status.
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("cmd.exe"),
            arguments: ["/c", "exit 3"]
        )
        #else
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "exit 3"]
        )
        #endif
        let result = try await _run(
            setup,
            input: StalledUntilCancelledInput(),
            output: .discarded,
            error: .discarded
        )
        #expect(result.terminationStatus == .exited(3))
    }

    #if !os(Windows)
    @Test(.timeLimit(.minutes(1)))
    func testInputCancelledAfterChildConsumesItReportsTerminationStatus() async throws {
        // Mirrors proxying a terminal: the input yields one line and then
        // stalls without reaching end-of-file. The child reads the line,
        // echoes it, and exits.
        let setup = TestSetup(
            executable: .path("/bin/sh"),
            arguments: ["-c", "read line; echo \"$line\"; exit 3"]
        )
        let result = try await _run(
            setup,
            input: StalledUntilCancelledInput(prefix: Array("hello\n".utf8)),
            output: .string(limit: 64),
            error: .discarded
        )
        #expect(result.terminationStatus == .exited(3))
        #expect(result.standardOutput.trimmingNewLineAndQuotes() == "hello")
    }
    #endif

    @Test(.timeLimit(.minutes(1)))
    func testCallerCancellationWithStalledInputStillThrows() async throws {
        // Here the caller cancels, not `run`, so `run` must still throw.
        #if os(Windows)
        let setup = TestSetup(
            executable: .name("powershell.exe"),
            arguments: ["-Command", "Start-Sleep -Seconds 9999"]
        )
        #else
        let setup = TestSetup(
            executable: .name("sleep"),
            arguments: ["9999"]
        )
        #endif
        let (started, startedContinuation) = AsyncStream<Void>.makeStream()
        let task = Task {
            try await _run(
                setup,
                input: StalledUntilCancelledInput(onStart: startedContinuation),
                output: .discarded,
                error: .discarded
            )
        }
        // Cancel only after the input starts, so the child is running.
        var iterator = started.makeAsyncIterator()
        _ = await iterator.next()
        task.cancel()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }
}

/// An input that writes `prefix`, then waits until cancelled and throws
/// `CancellationError`. That's how reading a terminal that never sends
/// end-of-file behaves.
private struct StalledUntilCancelledInput: InputProtocol {
    var prefix: [UInt8] = []
    var onStart: AsyncStream<Void>.Continuation? = nil

    func write(with writer: StandardInputWriter) async throws {
        self.onStart?.yield()
        if !self.prefix.isEmpty {
            _ = try await writer.write(self.prefix)
        }
        try await Task.sleep(for: .seconds(9999))
    }
}

// MARK: - Resource Management Tests

#if !os(Android) // Exit tests are not supported on Android
/// The number of open resources (file descriptors on POSIX, kernel handles on Windows) held by the current process.
private func openResourceCount() -> Int? {
    #if os(Windows)
    var count: DWORD = 0
    guard GetProcessHandleCount(GetCurrentProcess(), &count) else {
        return nil
    }
    return Int(count)
    #else
    // Count open fds by probing each descriptor number up to the soft limit.
    // This is portable across every POSIX target (Linux, Android, Darwin, the BSDs)
    let limit = Int(min(_subprocess_nofile_soft_limit(), UInt64(4096)))
    var count = 0
    for fd in 0..<limit where fcntl(CInt(fd), F_GETFD) != -1 {
        count += 1
    }
    return count
    #endif
}

extension SubprocessIntegrationTests {
    /// Run many subprocesses sequentially to make sure Subprocess does not leak fds.
    ///
    /// This test runs inside an exit test for two reasons:
    ///
    /// 1) Isolated process means no sibling test suites share its fd/handle table. That makes the
    /// resource count deterministic and lets us assert a strict threshold
    /// instead of relying on sampling/timing heuristics.
    ///
    /// 2) IODescriptor deinit now `fatalError`s if the descriptor is not closed. An exit test will
    /// help us catch fd leaks without crashing the whole test suite.
    @Test func testManySequentialRunsDoNotLeakResources() async throws {
        await #expect(processExitsWith: .success) {
            #if os(Windows)
            let executable: Executable = .name("cmd.exe")
            func makeArguments(_ i: Int) -> Arguments { ["/c", "echo", "hello-\(i)"] }
            #else
            let executable: Executable = .name("echo")
            func makeArguments(_ i: Int) -> Arguments { ["hello-\(i)"] }
            #endif

            // Warm up once so lazily-created singletons (the process-monitor
            // thread, AsyncIO's epoll/IOCP machinery, etc.) are allocated before
            // we sample the baseline.
            _ = try await Subprocess.run(executable, arguments: makeArguments(0), output: .string(limit: .max))
            guard let before = openResourceCount() else {
                #if compiler(>=6.3)
                try Test.cancel("Cannot determine the number of open resources")
                #else
                return
                #endif
            }

            let iterations = 500
            for i in 0..<iterations {
                let result = try await Subprocess.run(
                    executable,
                    arguments: makeArguments(i),
                    output: .string(limit: .max)
                )
                precondition(result.terminationStatus.isSuccess)
                precondition(result.standardOutput.contains("hello-\(i)") == true)
            }

            guard let after = openResourceCount() else {
                #if compiler(>=6.3)
                try Test.cancel("Cannot determine the number of open resources")
                #else
                return
                #endif
            }
            let delta = after - before

            precondition(
                delta < iterations,
                "Subprocess leaked \(delta) resources while iterating \(iterations) times."
            )
        }
    }

    /// Breaking out of a `.sequence` output stream before it reaches
    /// end-of-stream must not leak the underlying pipe descriptor.
    @Test func testBreakingOutOfSequenceOutputEarlyDoesNotLeakResources() async throws {
        await #expect(processExitsWith: .success) {
            #if os(Windows)
            let executable: Executable = .name("cmd.exe")
            func makeArguments(_ i: Int) -> Arguments { ["/c", "echo", "hello-\(i)"] }
            #else
            let executable: Executable = .name("echo")
            func makeArguments(_ i: Int) -> Arguments { ["hello-\(i)"] }
            #endif

            // Warm up once so lazily-created singletons are allocated before
            // we sample the baseline.
            _ = try await Subprocess.run(
                executable,
                arguments: makeArguments(0),
                input: .none,
                output: .sequence,
                error: .discarded
            ) { execution in
                for try await _ in execution.standardOutput {
                    break
                }
            }
            guard let before = openResourceCount() else {
                #if compiler(>=6.3)
                try Test.cancel("Cannot determine the number of open resources")
                #else
                return
                #endif
            }

            let iterations = 200
            for i in 0..<iterations {
                _ = try await Subprocess.run(
                    executable,
                    arguments: makeArguments(i),
                    input: .none,
                    output: .sequence,
                    error: .discarded
                ) { execution in
                    for try await _ in execution.standardOutput {
                        // Stop consuming before end-of-stream, the way an
                        // application that only wants the first chunk would.
                        break
                    }
                }
            }

            guard let after = openResourceCount() else {
                #if compiler(>=6.3)
                try Test.cancel("Cannot determine the number of open resources")
                #else
                return
                #endif
            }
            let delta = after - before

            precondition(
                delta < iterations,
                "Subprocess leaked \(delta) resources while breaking out of .sequence output early \(iterations) times."
            )
        }
    }
}
#endif // !os(Android)

// MARK: - Utilities
extension String {
    func trimmingNewLineAndQuotes() -> String {
        var characterSet = CharacterSet.whitespacesAndNewlines
        characterSet.insert(charactersIn: "\"")
        return self.trimmingCharacters(in: characterSet)
    }
}

// Easier to support platform differences
struct TestSetup {
    let executable: Subprocess.Executable
    let arguments: Subprocess.Arguments
    let environment: Subprocess.Environment
    let workingDirectory: FilePath?

    init(
        executable: Subprocess.Executable,
        arguments: Subprocess.Arguments,
        environment: Subprocess.Environment = .inherit,
        workingDirectory: FilePath? = nil
    ) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.workingDirectory = workingDirectory
    }
}

func _run<
    Input: InputProtocol,
    Output: OutputProtocol,
    Error: ErrorOutputProtocol
>(
    _ testSetup: TestSetup,
    platformOptions: PlatformOptions = PlatformOptions(),
    input: Input,
    output: Output,
    error: Error
) async throws -> ExecutionResult<Void, Output, Error> {
    return try await Subprocess.run(
        testSetup.executable,
        arguments: testSetup.arguments,
        environment: testSetup.environment,
        workingDirectory: testSetup.workingDirectory,
        platformOptions: platformOptions,
        input: input,
        output: output,
        error: error
    )
}

func _run<
    InputElement: BitwiseCopyable,
    Output: OutputProtocol,
    Error: ErrorOutputProtocol
>(
    _ testSetup: TestSetup,
    input: borrowing Span<InputElement>,
    output: Output,
    error: Error
) async throws -> ExecutionResult<Void, Output, Error> {
    return try await Subprocess.run(
        testSetup.executable,
        arguments: testSetup.arguments,
        environment: testSetup.environment,
        workingDirectory: testSetup.workingDirectory,
        input: input,
        output: output,
        error: error
    )
}

func _run<Result: ~Copyable, Input: InputProtocol, Output: OutputProtocol, Error: ErrorOutputProtocol>(
    _ setup: TestSetup,
    input: Input,
    output: Output,
    error: Error,
    body: ((Execution<Input, Output, Error>) async throws -> Result)
) async throws -> ExecutionResult<Result, Output, Error> {
    return try await Subprocess.run(
        setup.executable,
        arguments: setup.arguments,
        environment: setup.environment,
        workingDirectory: setup.workingDirectory,
        input: input,
        output: output,
        error: error,
        body: body
    )
}

extension FileDescriptor {
    /// Runs a closure and then closes the FileDescriptor, even if an error occurs.
    ///
    /// - Parameter body: The closure to run.
    ///   If the closure throws an error,
    ///   this method closes the file descriptor before it rethrows that error.
    ///
    /// - Returns: The value returned by the closure.
    ///
    /// If `body` throws an error
    /// or an error occurs while closing the file descriptor,
    /// this method rethrows that error.
    func closeAfter<R>(_ body: () async throws -> R) async throws -> R {
        // No underscore helper, since the closure's throw isn't necessarily typed.
        let result: R
        do {
            result = try await body()
        } catch {
            _ = try? self.close() // Squash close error and throw closure's
            throw error
        }
        try self.close()
        return result
    }
}

#if !os(Windows)
/// A thread-safe call counter. The retry driver invokes `attempt` sequentially,
/// but the cancellation test runs the driver inside a child `Task`, so the
/// counter must be safe to capture into a `@Sendable` closure.
private final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    @discardableResult
    func increment() -> Int {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.value += 1
        return self.value
    }

    var count: Int {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.value
    }
}

private enum FakeSpawnOutcome: Sendable, Equatable {
    case transientFailure
    case success
}
#endif // !os(Windows)
