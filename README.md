# Subprocess

Subprocess is a cross-platform Swift package for launching subprocesses, built from the ground up with Swift concurrency.

[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fswiftlang%2Fswift-subprocess%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/swiftlang/swift-subprocess) [![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fswiftlang%2Fswift-subprocess%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/swiftlang/swift-subprocess)


## Getting Started

To use `Subprocess` in a [SwiftPM](https://swift.org/package-manager/) project, add it as a package dependency in your `Package.swift`:

```swift
dependencies: [
    .package(
        url: "https://github.com/swiftlang/swift-subprocess.git",
        .upToNextMinor(from: "0.4.0")
    )
]
```

Then add the `Subprocess` module to your target dependencies:

```swift
.target(
    name: "MyTarget",
    dependencies: [
        .product(name: "Subprocess", package: "swift-subprocess")
    ]
)
```

`Subprocess` offers one [package trait](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0450-swiftpm-package-traits.md), `SubprocessFoundation`, which adds a dependency on `Foundation` and provides extensions on Foundation types like `Data`. This trait is enabled by default.


### Swift Versions

We'd like this package to quickly embrace Swift language and toolchain improvements that are relevant to its mandate. Accordingly, from time to time, new versions of this package require clients to upgrade to a more recent Swift toolchain release. Patch (i.e., bugfix) releases will not increase the required toolchain version, but any minor (i.e., new feature) release may do so.

The following table maps package releases to their minimum required Swift toolchain:

| Package version        | Swift version | Xcode release |
| ---------------------- | ------------- | ------------- |
| swift-subprocess 0.1.x | >= Swift 6.1  | >= Xcode 16.3 |
| swift-subprocess 0.2.x | >= Swift 6.1  | >= Xcode 16.3 |
| swift-subprocess 0.3.x | >= Swift 6.1  | >= Xcode 16.3 |
| swift-subprocess 0.4.x | >= Swift 6.1  | >= Xcode 16.3 |
| swift-subprocess 0.5.x | >= Swift 6.2  | >= Xcode 26   |
| swift-subprocess 1.0.x | >= Swift 6.2  | >= Xcode 26   |
| main                   | >= Swift 6.2  | >= Xcode 26   |

> [!NOTE]
> On Darwin, the Xcode column states an SDK requirement as well as a toolchain requirement. Foundation and the other SDK modules come from the active Xcode, so a toolchain installed from swift.org still needs the listed Xcode selected through `xcode-select` or `DEVELOPER_DIR`.


## Feature Overview

### Run and Collect Output

The simplest way to use `Subprocess` is to run a process and collect its output:

```swift
import Subprocess

let result = try await run(.name("ls"), output: .string(limit: 4096))

print(result.processIdentifier) // e.g. 1234
print(result.terminationStatus) // e.g. exited(0)
print(result.standardOutput)    // e.g. Optional("LICENSE\nPackage.swift\n...")
```

This returns an `ExecutionResult` containing the process identifier, termination status, and collected standard output and standard error.


### Run with a Custom Closure

For more control, pass a closure that runs while the subprocess is active. The closure receives a single `Execution` value that you use to send signals, write to standard input, and stream standard output and standard error.

> [!CAUTION]
> The `Execution`, `SubprocessOutputSequence`, and `StandardInputWriter` values are valid only for the duration of the closure. Don't let them escape the closure.

You opt into each interactive stream by choosing the matching input or output type:

| To do this... | Pass this... | Then read from... |
| --- | --- | --- |
| Write to standard input from the closure | `input: .inputWriter` | `execution.standardInputWriter` |
| Stream standard output | `output: .sequence` | `execution.standardOutput` |
| Stream standard error | `error: .sequence` | `execution.standardError` |

Stream standard output line by line:

```swift
import Subprocess

let result = try await run(
    .path("/usr/bin/tail"),
    arguments: ["-f", "/path/to/nginx.log"],
    input: .none,
    output: .sequence,
    error: .discarded
) { execution in
    for try await line in execution.standardOutput.strings() {
        if line.contains("500") {
            // Oh no, 500 error
        }
    }
}
```

Write to standard input and read from standard output:

```swift
let result = try await run(
    .name("cat"),
    input: .inputWriter,
    output: .sequence,
    error: .discarded
) { execution in
    async let reading: Void = {
        for try await line in execution.standardOutput.strings() {
            print(line) // "Hello, Subprocess!"
        }
    }()

    try await execution.standardInputWriter.write("Hello, Subprocess!\n")
    try await execution.standardInputWriter.finish()
    try await reading
}
```

The closure-based `run` returns an `ExecutionResult`. Access the closure's return value with `result.closureResult`, and the termination status with `result.terminationStatus`.

Because `input`, `output`, and `error` are separate parameters, you can mix streaming and capturing in the same call. For example, stream standard output from the closure while collecting standard error as a string, and return the closure's own value through `closureResult`:

```swift
let result = try await run(
    .path("/my/app"),
    input: .none,
    output: .sequence,
    error: .string(limit: 4096)
) { execution in
    var lineCount = 0
    for try await _ in execution.standardOutput.strings() {
        lineCount += 1
    }
    return lineCount
}

print(result.closureResult) // The line count returned from the closure.
print(result.standardError) // The captured standard error.
```

Stream both standard output and standard error, writing to standard input from the same closure:

```swift
try await run(
    .path("/my/app"),
    input: .inputWriter,
    output: .sequence,
    error: .sequence
) { execution in
    try await withThrowingTaskGroup { group in
        group.addTask {
            for try await line in execution.standardOutput.strings() { /* ... */ }
        }
        group.addTask {
            for try await line in execution.standardError.strings() { /* ... */ }
        }
        group.addTask {
            _ = try await execution.standardInputWriter.write("Hello Subprocess")
            try await execution.standardInputWriter.finish()
        }
        try await group.waitForAll()
    }
}
```

In the closure-based API, output streams are delivered as an `SubprocessOutputSequence` — an asynchronous sequence of `Buffer` values. Each `Buffer` provides access to its bytes via `withUnsafeBytes(_:)` or the `bytes` property (a `RawSpan`).

The preferred way to convert `Buffer` to `String` is to read output line by line using `.strings()`. You can optionally specify an encoding and buffering policy:

```swift
for try await line in execution.standardOutput.strings(
    bufferingPolicy: .maxLineLength(1024),
    as: UTF16.self
) {
    // ...
}
```

`StandardInputWriter` supports writing `[UInt8]`, `String`, `RawSpan`, and (with the `SubprocessFoundation` trait) `Data`. Call `finish()` when done writing.


### Customizable Execution

Configure arguments, environment variables, and the working directory:

```swift
import Subprocess

let result = try await run(
    .path("/bin/ls"),
    arguments: ["-a"],
    // Inherit environment values from the calling process
    // and add NewKey=NewValue
    environment: .inherit.updating(["NewKey": "NewValue"]),
    workingDirectory: "/Users/",
    output: .string(limit: 4096)
)
```

For reusable configurations, construct a `Configuration` value directly:

```swift
let config = Configuration(
    .name("my-tool"),
    arguments: ["--verbose"],
    environment: .inherit
)
let result = try await run(config, output: .string(limit: 4096))
```


### Input and Output Options

By default, `Subprocess`:
- Provides no input to the subprocess
- Discards the subprocess's standard error

For the collected-result API, you must specify how to capture standard output.

**Input options:**

| Usage | Description |
| --- | --- |
| `.none` | No input (default) |
| `.fileDescriptor(_:closeAfterSpawningProcess:)` | Read from a file descriptor |
| `.currentStandardInput` | Read from the calling process's standard input |
| `.string(_:)` or `.string(_:using:)` | Read from a string with optional encoding |
| `.array(_:)` | Read from a `[UInt8]` array |
| `Span<BitwiseCopyable>` | Read from a span (passed directly as the `input` parameter) |
| `.inputWriter` | Write from the closure via `execution.standardInputWriter` (closure-based `run` only) |
| `.data(_:)` | Read from `Data` (requires `SubprocessFoundation`) |
| `.sequence(_:)` | Read from a `Sequence<Data>` or `AsyncSequence<Data>` (requires `SubprocessFoundation`) |


**Output options:**

| Usage | Description |
| --- | --- |
| `.discarded` | Discard output |
| `.fileDescriptor(_:closeAfterSpawningProcess:)` | Write to a file descriptor |
| `.currentStandardOutput` or `.currentStandardError` | Write to the calling process's standard output or standard error |
| `.string(limit:)` or `.string(limit:encoding:)` | Collect as `String?` |
| `.bytes(limit:)` | Collect as `[UInt8]` |
| `.sequence` | Stream to the closure via `execution.standardOutput` or `execution.standardError` (closure-based `run` only) |
| `.data(limit:)` | Collect as `Data` (requires `SubprocessFoundation`) |
| `.combinedWithOutput` | Merge standard error into the standard output stream (error parameter only) |

The `limit` parameter specifies the maximum number of bytes to collect. `Subprocess` throws an error if the subprocess produces more output than the limit allows.

Use `.combinedWithOutput` for the `error` parameter to merge standard output and standard error into a single stream, equivalent to the shell redirection `2>&1`:

```swift
let result = try await run(
    .name("my-tool"),
    output: .string(limit: 4096),
    error: .combinedWithOutput
)
// result.standardOutput contains both standard output and standard error
```


### Graceful Teardown

When a calling task is cancelled, `Subprocess` can perform a configurable teardown sequence before forcefully terminating the subprocess. Set this up via `PlatformOptions.teardownSequence`:

```swift
let serverTask = Task {
    var platformOptions = PlatformOptions()
    platformOptions.teardownSequence = [
        .gracefulShutDown(allowedDurationToNextStep: .seconds(5))
    ]

    let result = try await run(
        .name("server"),
        platformOptions: platformOptions,
        output: .string(limit: 1024)
    )
}

// If serverTask is cancelled, Subprocess will:
// 1. Attempt a graceful shutdown (SIGTERM on Unix)
// 2. Wait up to 5 seconds for the process to exit
// 3. Send SIGKILL if the process hasn't exited
serverTask.cancel()
```

On Unix, you can also send specific signals as teardown steps:

```swift
platformOptions.teardownSequence = [
    .send(signal: .interrupt, allowedDurationToNextStep: .seconds(2)),
    .gracefulShutDown(allowedDurationToNextStep: .seconds(5))
]
```

The teardown sequence always concludes by sending a termination signal.

You can also trigger a teardown manually from within the closure via `execution.teardown(using:)`, or send individual signals on Unix with `execution.send(signal:)`.


### Platform-Specific Options and Escape Hatches

`PlatformOptions` provides platform-specific settings for the subprocess:

- **Unix:** `userID`, `groupID`, `supplementaryGroups`, `processGroupID`, `createSession`
- **macOS:** All Unix options, plus `qualityOfService` and `preSpawnProcessConfigurator`
- **Windows:** user credentials for starting the process as another user, console behavior, and window style

On macOS, `preSpawnProcessConfigurator` provides direct access to the underlying `posix_spawn` attributes and file actions:

```swift
import Darwin
import Subprocess

var platformOptions = PlatformOptions()
platformOptions.preSpawnProcessConfigurator = { spawnAttr, fileAttr in
    var flags: Int16 = 0
    posix_spawnattr_getflags(&spawnAttr, &flags)
    posix_spawnattr_setflags(&spawnAttr, flags | Int16(POSIX_SPAWN_SETSID))
}
let result = try await run(.path(...), platformOptions: platformOptions)
```

On Windows, `preSpawnProcessConfigurator` provides direct access to the underlying creation flags and startup info `STARTUPINFOW` used to call `CreateProcessW`:

```swift
import Darwin
import WinSDK

var platformOptions = PlatformOptions()
platformOptions.preSpawnProcessConfigurator = { creationFlags, startupInfo in
    creationFlags |= DWORD(CREATE_NEW_CONSOLE)
}
let result = try await run(.path(...), platformOptions: platformOptions)
```

See the `PlatformOptions` documentation for a complete list of configurable parameters on each platform.


### Typed Commands

A string array can't tell a typo from a flag, and the only way to test a command line is to run the program. The `SubprocessCommands` library describes a program's command line as a Swift type, so the compiler checks it and tests can assert the exact arguments without spawning anything:

```swift
import Subprocess
import SubprocessCommands

struct Echo: OutputCommand {
    var words: [String]

    func configuration() -> Configuration {
        Configuration(executable: .name("echo"), arguments: Arguments(words))
    }
}

let output = try await Echo(words: ["hello", "world"]).output(limit: 1024)
```

Add the `SubprocessCommands` product of this package to your target's dependencies, next to `Subprocess`.

The `GenerateTypedCommands` build-tool plugin can generate these types from a tool's `--experimental-dump-help` output, or from a short hand-written description in the same format, so that `Commands.git(.workingDir("/repo")).commit(.message("initial"))` is checked by the compiler. It works with SwiftPM targets; targets in an Xcode project are not supported yet. See the `SubprocessCommands` documentation, the [design proposal](Documentation/Proposals/typed-commands.md), and the runnable package in [Examples/TypedCommands](Examples/TypedCommands).

### Cross-Platform Support

`Subprocess` provides feature parity across all supported platforms, along with platform-specific options for each.

| **Platform**                       | **Testing**[^testing] |
| ---------------------------------- | --------------------- |
| **macOS**                          | Automated             |
| **Ubuntu 22.04**                   | Automated             |
| **Ubuntu 24.04**                   | Automated             |
| **Red Hat Universal Base Image 9** | Automated             |
| **Debian 12**                      | Automated             |
| **Amazon Linux 2023**              | Automated             |
| **Windows 11**                     | Automated             |
| **Android**                        | Automated             |
| **FreeBSD**                        | Automated             |
| **Static Linux SDK**               | Build only            |
| **OpenBSD**                        | Manual                |

[^testing]: **Automated** platforms are built and tested in CI on every pull request. **Build only** platforms are built (but not tested) in CI on every pull request. **Manual** platforms are tested on a best-effort basis by maintainers.

## Documentation

The latest API documentation can be viewed by running the following command:

```
swift package --disable-sandbox preview-documentation --target Subprocess
```


## Contributing to Subprocess

Subprocess is part of the Foundation project. Discussion and evolution take place on the [Swift Foundation Forum](https://forums.swift.org/c/related-projects/foundation/99).

If you find something that looks like a bug, please open a [Bug Report][bugreport]! Fill out as many details as you can.

[bugreport]: https://github.com/swiftlang/swift-subprocess/issues/new?assignees=&labels=bug&template=bug_report.md


## Code of Conduct

Like all Swift.org projects, we would like the Subprocess project to foster a diverse and friendly community. We expect contributors to adhere to the [Swift.org Code of Conduct](https://swift.org/code-of-conduct/).


## Contact Information

The Foundation Workgroup communicates with the broader Swift community using the [forum](https://forums.swift.org/c/related-projects/foundation/99) for general discussions.

The workgroup can also be contacted privately by messaging [@foundation-workgroup](https://forums.swift.org/new-message?groupname=foundation-workgroup) on the Swift Forums.
