# Using typed commands

Describe a program as a Swift type, then run, stream, and test it without repeating strings.

## Overview

A type that conforms to ``Command`` describes one runnable invocation of a program. Its ``Command/configuration()`` method returns the `Configuration` that Subprocess runs, so mistakes in the command line become compile errors in your own code, and the command line itself is plain data you can inspect.

### Describe a command

```swift
import Subprocess
import SubprocessCommands

struct Echo: OutputCommand {
    var words: [String]
    var omitNewline = false

    func configuration() -> Configuration {
        Configuration(
            executable: .name("echo"),
            arguments: Arguments((omitNewline ? ["-n"] : []) + words)
        )
    }
}
```

Conform to ``OutputCommand`` instead of ``Command`` when the program's standard output is meaningful to collect as text.

### Run a command

`run` takes the same `input`, `output`, and `error` arguments as Subprocess's own `run`, with the same defaults, and returns the same kind of result:

```swift
let result = try await Echo(words: ["hello"]).run(output: .string(limit: 1024))
```

For an ``OutputCommand``, `output(limit:)` is a shortcut that collects standard output as a string. Like `run`, it discards standard error unless you pass `error`:

```swift
let text = try await Echo(words: ["hello"]).output(limit: 1024)
let loud = try await Echo(words: ["hello"]).output(limit: 1024, error: .currentStandardError)
```

### Stream output

`output(body:)` hands the program's standard output to an asynchronous closure while the program is still running, and returns whatever the closure returns:

```swift
let byteCount = try await Echo(words: ["a", "b"]).output { sequence in
    var count = 0
    for try await buffer in sequence {
        count += buffer.count
    }
    return count
}
```

An error thrown by the closure is rethrown. An unsuccessful exit is reported after the closure returns, so the closure still sees everything the program wrote before it failed.

### Handle failures

Unlike Subprocess's own `run`, which treats a non-zero exit as a normal result, typed commands throw ``CommandError`` by default. The error carries the termination status and the configuration that was run. Pass `throwOnFailure: false` to get the result back and inspect its termination status yourself.

### What a failure reports

The description of a ``CommandError`` is safe to log. It names the command and how the program terminated, and never the arguments or the environment, because those can hold secrets such as tokens and passwords. A generated command reports its executable, its subcommands, and the names of the options and flags that were set, and never an option's value or a positional argument, so a failed `tar --create --file -v` shows exactly that and not the archive or the files.

A hand-written command reports only its executable. Override `invocationSummary` to say more, and include only what is safe to show:

```swift
struct Deploy: Command {
    var site: String
    var token: String

    func configuration() -> Configuration {
        Configuration(executable: .name("deploy"), arguments: [site, "--token", token])
    }

    // Safe to show: the token is left out.
    var invocationSummary: String { "deploy \(site)" }
}
```

The error's `configuration` still holds the full arguments and environment for code that needs them, so don't log it when either can contain a secret.

The error carries no output, and standard error is discarded by default, so to see why a command failed, ask for it and keep the result:

```swift
let result = try await command.run(output: .discarded, error: .string(limit: 4096), throwOnFailure: false)
if !result.terminationStatus.isSuccess {
    print(result.standardError ?? "")
}
```

The error's `configuration` includes the arguments and environment, so don't log it for a command whose arguments contain a secret.

### Override the configuration

`run` and both `output` methods take optional `environment`, `workingDirectory`, and `platformOptions` arguments. When you pass one, it replaces the value in the command's own configuration. When you don't, the command's value is used:

```swift
let text = try await Echo(words: ["hello"]).output(
    environment: .inherit.updating(["LC_ALL": "C"]),
    workingDirectory: "/tmp",
    limit: 1024
)
```

Like the rest of Subprocess, a string literal for `workingDirectory` needs `import System`, or `import SystemPackage` on platforms without the System framework.

### Add your own conveniences

Shortcuts that are specific to your program belong in your code, built on the same methods. For example, a client that often runs commands without showing their output can add one line:

```swift
extension Command {
    func runQuietly() async throws {
        _ = try await self.run(output: .discarded)
    }
}
```

### Test a command without running it

``Command/configuration()`` is a pure function, so a test can assert the exact command line:

```swift
#expect(Echo(words: ["a"], omitNewline: true).configuration().arguments == ["-n", "a"])
```

Because a command is a value, the same one can also drive an integration test that runs the program for real, independently of the program that normally launches it. That checks that the command can be driven correctly from the typed command, including on paths of the program that an ordinary smoke test would not reach.
