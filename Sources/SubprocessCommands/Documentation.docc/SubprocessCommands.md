# ``SubprocessCommands``

Describe a program's command line as Swift types, so the compiler checks it and tests can assert it without running anything.

## Overview

Running a program with `Subprocess` means naming an executable and passing an array of strings. A typo in a flag only shows up when the program runs, and the only way to test an invocation is to run it. Complex programs sometimes start external processes on paths that are not the typical one, which makes a mistyped option harder still to catch with an ordinary smoke test.

SubprocessCommands adds a layer where a command is a type. Its properties capture the flags, options, and arguments the program accepts, and its command line is plain data:

```swift
struct Echo: OutputCommand {
    var words: [String]

    func configuration() -> Configuration {
        Configuration(executable: .name("echo"), arguments: Arguments(words))
    }
}

let output = try await Echo(words: ["hello", "world"]).output(limit: 1024)
```

You can write these types by hand, or generate them from a description of the tool with the `GenerateTypedCommands` build-tool plugin.

## Topics

### Essentials

- <doc:UsingTypedCommands>
- ``Command``
- ``OutputCommand``

### Failures

- ``CommandError``

### Generating commands

- <doc:GeneratingCommands>
