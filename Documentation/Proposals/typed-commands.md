# Typed Commands

* Status: **Draft.** A working implementation accompanies this proposal. Enum values and parsing strategies are deferred until a tool description needs them; see the open questions.
* Targets: `SubprocessCommands` (library), `GenerateTypedCommands` (SwiftPM build-tool plugin), `generate-typed-commands` (the executable the plugin runs; an executable target, not a product), `TypedCommandGenerator` (the internal library behind the executable, not a product)
* Prior art: swiftly's internal `ModeledCommandLine` and `GenerateCommandModels`, which this generalizes, in [swiftly](https://github.com/swiftlang/swiftly)

## Introduction

Today a Subprocess call names an executable and passes an array of strings:

```swift
let result = try await run(.name("echo"), arguments: ["-n", "hello", "world"], output: .string(limit: 1024))
```

Nothing checks the flags, their order, or which ones take values. A typo only shows up at run time, and the only way to test the invocation is to run the program. That is harder than it sounds: complex programs sometimes start external processes in situations that are not on the typical execution path, such as a recovery branch, a rarely used feature, or a platform-specific fallback, so a misspelled option can survive every ordinary smoke test.

This proposal adds a layer where a command is a Swift type that knows the flags, options, and arguments of one program, so the type checker validates call sites:

```swift
let command = Commands.echo(.noNewline, text: ["hello", "world"])

let output = try await command.output(limit: 1024)  // "hello world"

// A unit test asserts the exact arguments without launching anything:
#expect(command.configuration().arguments == ["-n", "hello", "world"])
```

Parent options, subcommands, and their own options keep their order, which is where hand-written arrays go wrong:

```swift
let tar = Commands.tar(.directory("/tmp/work"))
    .create(.archive("out.tar"), .compressed, .verbose, files: ["a", "b"])

#expect(tar.configuration().arguments
    == ["-C", "/tmp/work", "--create", "--file", "out.tar", "-z", "-v", "a", "b"])
```

The analogy is `UnsafePointer` versus `Span`: the raw form stays available, and the checked form is the one to prefer.

* **Typos stay out of command invocations.** Flag and subcommand names become identifiers the compiler resolves, and code completion lists the options a program accepts.
* **Invocations are testable.** Building a command is a pure function, so a test can assert the exact command line without spawning anything. The same value can also drive an integration test that really launches the program, independently of the program that normally runs it, which checks that the command can be driven correctly from the typed command.
* **Failures are typed.** A non-zero exit throws `CommandError`, carrying the termination status and the configuration that ran.
* **It is additive.** A new product, no new package dependency, and `Subprocess` is unchanged.

## Overview

Three layers; each is useful without the ones above it.

1. **Runtime protocols** (`SubprocessCommands`): `Command`, `OutputCommand`, and `CommandError`. Anyone can hand-write command types against these.
2. **Generator** (`generate-typed-commands`): turns swift-argument-parser `ToolInfo` JSON (`--experimental-dump-help`) into command types. Programs that don't use ArgumentParser get a hand-written JSON file in the same schema.
3. **Build-tool plugin** (`GenerateTypedCommands`): finds the JSON files in a target, passes them and an optional `subprocess-commands.json` to the generator, and compiles the result into the target.

## Using it

Apply the plugin to a target and put the tool descriptions in a directory of that target:

```swift
// Package.swift
.executableTarget(
    name: "Tool",
    dependencies: [
        .product(name: "Subprocess", package: "swift-subprocess"),
        .product(name: "SubprocessCommands", package: "swift-subprocess"),
    ],
    // Keep tool descriptions out of the target's sources and resources.
    exclude: ["Commands", "subprocess-commands.json"],
    plugins: [.plugin(name: "GenerateTypedCommands", package: "swift-subprocess")]
)
```

The types are generated into the target at build time, with no checked-in output. The tool description is the only file you need: every command you can run as written gets `run` and `output` by default, and the extension file only adjusts what the description can't say. A runnable version lives in `Examples/TypedCommands`. Placing descriptions in `Sources/Tool/Commands/` is a convention; any directory of the target works.

### The JSON files

**Tool description.** For a swift-argument-parser tool, dump it: `tool --experimental-dump-help > Sources/Tool/Commands/tool.json`. A program that doesn't use ArgumentParser gets a short hand-written file in the same schema, such as this one for `echo`:

```json
{
  "serializationVersion": 0,
  "command": {
    "commandName": "echo",
    "arguments": [
      { "kind": "flag", "valueName": "noNewline", "names": [{ "kind": "short", "name": "n" }] },
      { "kind": "positional", "valueName": "text", "isOptional": true, "isRepeating": true }
    ]
  }
}
```

**Extension file.** What the schema can't say lives in an optional `<tool>-ext.json` next to the description, which is read automatically. An extension file like this one for `tar`:

```json
{
  "version": 1,
  "arguments": [{ "path": "--create.archive", "type": "file" }]
}
```

* `arguments` adjusts an argument, addressed by its dotted path (raw subcommand names, then the value name) or, for an option or flag, by its spelling (`build.--output`). When both match, the spelling wins, and a spelling is the only way to address one of several arguments of a command that share a value name. `type` is `string` (the default), `file` (`FilePath`), `int`, `double`, `bool`, `date`, `uuid`, `url`, or any dotted Swift type name such as `MyApp.Level`. `format` applies to a `date` only and is `iso8601` (the default), `date`, or `unix`, all in UTC. `style` is `separate` (the default, `--opt value`), `equals` (`--opt=value`), or `joined` (`-Ovalue`), and applies to options only. `name` is a Swift name that replaces the one derived from the argument, to resolve a name clash (see the name checks below). An unknown value is an error naming the command and argument.
* `runnable` and `output` add conformance to `Command` or `OutputCommand` for commands that aren't runnable by default (a parent, or `"."` for a tool with subcommands that also runs on its own). Leaves and parents with a default subcommand already conform to `OutputCommand`, and `OutputCommand` wins when several apply.
* `commands` selects which commands of the tool to generate, with the semantics of the configuration's `commands` setting below. It overrides the configuration's entry for the tool, so a description can carry its own selection.
* `subcommands` maps the name a subcommand has under a driver to the file that describes it; see Drivers below.
* Unknown keys in an extension file, in an entry of `arguments` or `subcommands`, and in the configuration are errors that name the file and the key, so a typo such as `runable` can't silently do nothing. The `ToolInfo` input stays lenient, so newer swift-argument-parser output still loads. Both files also accept an optional `version` key, currently `1`; any other value is an error, so the formats can change later.

**Drivers.** Some commands are drivers whose subcommands are separate executables, such as `swift` with `swift-build`, `swift-package`, and `swift-sdk`. Each subcommand can have a description of its own, regenerated with `--experimental-dump-help` (`swift package --experimental-dump-help > Commands/swift-package.json`), and the driver's extension file maps the name each has under the driver to its file: `{ "subcommands": { "build": { "file": "swift-build.json" } } }`. The generator composes them into one description before emitting, so the emitter is unchanged.

* The mapping key names the subcommand whatever the child calls itself, and an entry may restate its `abstract` or `shouldDisplay`.
* A child's own extension file is read with its paths moved under the new name, and a file named by a driver is not also generated on its own.
* An entry replaces a subcommand of the same name in the driver's own description, and one file may be named by several drivers.
* A subcommand file must be a `.json` description in the same target, so that the plugin can read it and track it.
* A `commands` selection in a child's extension file is rejected in favor of one in the driver's own, because a flat selection cannot restrict one child while keeping its siblings whole.
* The generated command runs the driver with the subcommand first (`swift build ...`), so it works without `swift-build` on `PATH`.

**Configuration.** Build-tool plugins cannot take arguments, so settings live in an optional `subprocess-commands.json` at the root of the target:

```json
{
  "version": 1,
  "namespace": "Commands",
  "access": "public",
  "declareNamespace": true,
  "includeHidden": false,
  "imports": ["MyApp"],
  "include": ["Commands/*.json"],
  "exclude": ["Commands/experimental-*.json"],
  "commands": { "swift": ["build", "package.reset", "sdk.install"] }
}
```

* `namespace` must be a Swift identifier, and a dotted one needs `declareNamespace: false`. `access` is `public`, `package`, or `internal`.
* Patterns are relative to the configuration file's directory, and an input outside that directory is matched by its absolute path. `*` and `?` match within one path component, and a `**` component matches any number of components. `.` components are ignored, brackets and braces have no special meaning, and matching is case-sensitive. `exclude` wins over `include`.
* With no configuration, or no `include`, every `**/*.json` is a candidate. The configuration file itself and `-ext.json` files are never tools.
* `commands` maps a tool name to the dotted command paths to generate, such as `swift: ["build", "package.reset"]`. A command is generated if it is selected, a descendant of a selected command, or an ancestor of one, so `package.reset` brings `package` along but not `package.clean`, while selecting `package` brings all its children. A tool that isn't listed generates everything. A path that matches no command is an error, so a typo can't silently generate nothing, and hidden commands still need `includeHidden`.
* `imports` lists modules to import into the generated file, for the custom types an extension file names. Each is imported with the access level of the generated declarations (`public import MyApp` for `public`) and must be a module name, optionally dotted.

## Detailed design

### Layer 1: runtime protocols

```swift
public protocol Command {
    func configuration() -> Configuration
}

public protocol OutputCommand: Command {}
```

`Command.run(environment:workingDirectory:platformOptions:input:output:error:throwOnFailure:)` builds the configuration, applies the overrides, and calls `Subprocess.run`; its `input`, `output`, and `error` parameters and their defaults are those of `Subprocess.run`. `OutputCommand.output(environment:workingDirectory:platformOptions:limit:error:throwOnFailure:)` collects standard output as a string, and `output(...body:)` streams it.

* **Overrides.** `environment`, `workingDirectory`, and `platformOptions` are optional. When non-`nil`, the value replaces the one in the command's own configuration; `nil` leaves the command's value in place. 
* **Exit status.** Core `run` treats a non-zero exit as a normal result. Typed commands throw `CommandError` (carrying the termination status and the whole configuration, including its arguments and environment; its description names only the command, never the arguments) by default, because callers of a typed command almost always want failure to stop them. `throwOnFailure: false` restores the core behavior, and is also how to read the program's standard error when it fails (pass `error: .string(limit:)`), because the error carries no output. Whether the error should carry output is out of scope (open question 13).
* **Standard streams.** `run` and `output` take `input`, `output`, and `error` arguments with the same types and defaults as `Subprocess.run`, so a typed command behaves like the call it replaces. There is deliberately no `quiet` convenience that inherits or discards the standard streams: a client adds one as an extension (`run(output: .discarded)` is one line).
* **Streaming.** `output(body:)` hands the program's standard output to `body` as an asynchronous sequence of buffers while the program is still running, and returns what `body` returns. Standard error goes where `error` says (discarded by default). Errors thrown by `body` are rethrown, and an unsuccessful exit throws `CommandError` after `body` finishes, unless `throwOnFailure` is `false`, so `body` still sees everything written before the failure.
* **Which types conform.** A parent such as `git` is not runnable, only `git commit` is. The generator therefore makes every leaf command (one with no subcommands) and every parent that has a default subcommand conform to `OutputCommand`, so a tool description alone is enough to get `run` and `output`; the extension file's `runnable` and `output` lists add the commands it can't infer, such as a parent that is also runnable on its own. `OutputCommand` marks the commands whose standard output is meaningful to collect as text, so `output` is not offered on every command.
* **Failure summaries.** Every generated command also gets an `invocationSummary` built from the executable, its subcommands, and the spelling of each option or flag that is set. Option values and positional arguments are never included, so `CommandError`'s description is safe to log. A hand-written command gets the executable alone unless it overrides `invocationSummary`.
* **Value types.** A value is written with `String(describing:)`, so a type of the client's own works when its `description` is the text the tool expects. It must be `Sendable` and `Hashable` because the generated `Option` enum is, and at least as visible as the generated API. `Date` is the one exception: its description is not a format tools read, so it is written in one of three named UTC formats (`iso8601`, `date`, `unix`), and any other format is a custom type away. No protocol is added to `SubprocessCommands`, which keeps it free of Foundation, and the generated file imports Foundation only when a `date`, `uuid`, or `url` argument is used. The generator only emits the type's name, so the compiler checks that it exists and conforms.

### Layer 2: generator

The generator decodes `ToolInfoV0` with its own minimal `Decodable` mirror, so swift-subprocess takes no dependency on swift-argument-parser. Decoding of the `ToolInfo` input is lenient: absent arrays and booleans default, so hand-written JSON stays short, and `parsingStrategy` is kept as an open string so newer argument-parser values don't break it. An unsupported `serializationVersion` is rejected up front with a typed error.

**Generated shape.** For a tool `lipo` with a `-create` subcommand:

```swift
extension Commands {
    public static func lipo(executable: Executable = LipoCommand.defaultExecutable, inputFile: [FilePath]) -> LipoCommand

    public struct LipoCommand: Sendable {
        public func create(_ options: CreateCommand.Option...) -> CreateCommand
        public struct CreateCommand: OutputCommand, Sendable { /* holds its parent */ }
    }
}
```

* The tool is a static function on the namespace; subcommands are instance methods on their parent, and each subcommand value holds its parent.
* Types are `UpperCamel` with a `Command` suffix (`diff-index` becomes `DiffIndexCommand`). Functions, properties, and enum cases are `lowerCamel`. Swift keywords are escaped with backticks.
* Names come from an argument's value name, which swift-argument-parser sets to the property name unless the author customizes it (a customized value name `file` on `--output` yields `.file(...)`), and otherwise from its preferred spelling. An `arguments` entry's `name` overrides it.
* Flags and options form a nested `Option` enum: flags have no payload, options carry one value. Options are variadic at the call site, so only positional arguments are required parameters: a required option is not enforced at compile time. An argument with several long names (`--enable-netrc` and `--disable-netrc`) has a case for each, so both polarities are reachable.
* Positional arguments are stored properties: repeating ones are arrays, optional ones are optional or defaulted.
* Hidden arguments and subcommands (`shouldDisplay: false`) are skipped by default, so the generated API mirrors the tool's documented surface. Of the descriptions in the test corpus only `swift` has any (hundreds); `includeHidden` in the configuration or `--include-hidden` on the command line generates them too.
* `configuration()` is the contract. It concatenates the parent's arguments, the subcommand token, then the command's own options and positionals, and wraps the result in a `Configuration`. The helpers behind it (`commandArguments()`, `summaryComponents()`, `Option.arguments()` and `Option.spelling()`) and the initializers are internal, and `parent` is a constant, so the factory functions are the one way to build a command and none of that mechanism becomes API of the client's module.

**Executable.** `generate-typed-commands --output-file <path> [--config <path>] [--namespace N] [--access public|package|internal] [--no-namespace-declaration] [--include-hidden] [-h|--help] [--] <tool.json>...`. Errors name the offending file or command, and for a subcommand file the driver's extension file and the key that named it. Decoding errors say what is wrong and where. `-ext.json` files passed as inputs are ignored, and command-line options override the configuration file. The output file is always written; if the inputs select no tool, a warning goes to standard error. Its behavior is a library function (`GeneratorInvocation.execute`), which returns the text for each stream and the exit status, so it is unit tested and the executable only prints the result.

**Name checks.** Two arguments or subcommands of one command that would get the same Swift name (or whose types would share a name, such as `a-b` and `AB`), or an argument that would clash with a member the generated type declares (`configuration`, `commandArguments`, `summaryComponents`, `invocationSummary`, `options` when there are options, `executable` on the tool, `parent` on a subcommand, `arguments` and `spelling` among an option's cases), are an error that names the command, the Swift name, both original spellings, and the path to use to rename one, instead of source that fails to compile. The namespace must be a Swift identifier, and a dotted one needs `declareNamespace: false`. Names with no letters or digits, tools that would declare the same name, extension entries (`arguments`, `runnable`, `output`) that match nothing, an argument with a non-default parsing strategy, and a selection of a hidden command without `includeHidden` are errors too.

**Not implemented yet:** enums from `allValueStrings` and `parsingStrategy`. No description in the corpus uses either, so they wait for a real need. A description that uses a non-default parsing strategy is rejected until it is supported.

### Layer 3: plugin

* The plugin scans the target directory for JSON itself and passes every candidate plus `--config` to the executable, which applies the filter. This keeps the glob logic in tested library code, because plugins cannot link library targets. All candidates and the configuration are declared as inputs so edits trigger regeneration.
* If the filter leaves nothing, the generator still writes a header-only file, because a build command must produce its declared output, and warns on standard error so a mistyped pattern doesn't go unnoticed. If the target has no JSON at all, the plugin does nothing.
* Every JSON file in the target is a candidate, so unrelated JSON (a fixture or a resource) must be excluded, or it fails the build as an invalid description. Subcommand files of a driver must live in the target too, because the plugin can only read and track files there.

### Testing

* A command's `configuration()` is pure, so generated and hand-written commands are tested by asserting `configuration().arguments`.
* Generator output is checked against golden files for 13 real tool descriptions. The goldens live in the `GeneratedCommandsTests` target, where they are also compiled, so a golden that stops compiling fails the build. `UPDATE_GOLDENS=1` rewrites them.
* Goldens are for small tools. The `swift` description generates over 500 KB, so it is not a golden. Instead a trimmed copy (`build`, `package`, and `sdk`, about 190 KB, keeping a couple of hidden arguments) lives in `Tests/GeneratedCommandsTests/Stress` as a driver plus one description per subcommand, and the plugin is applied to that test target. The commands are generated and compiled on every build with no checked-in output, which also exercises the plugin in the repository's own build, on every platform that runs the tests (so far only macOS has been checked). Behavior tests assert real argument vectors through the generated API.
* The glob matcher, configuration, input selection, name checks, command-line behavior (help, `--`, warnings, and every error message), and end-to-end file generation have their own unit tests.
* `Examples/TypedCommands` exercises the plugin through a real build, including a decoy JSON file the include filter must exclude. It is a separate package, so no CI job builds it yet.
* Spawning tests cover the runtime layer and one generated command, `echo`, which is run through `output(limit:)`.


## Source and ABI compatibility

Purely additive: new library, plugin, and executable targets. `Subprocess` itself is unchanged. The generator and plugin targets import Foundation, but they are host-side tooling: a client's dependency graph builds only the products it uses, and the Foundation-free trait of `Subprocess` is unaffected.

## Alternatives considered

* **Put the protocols in `Subprocess`.** This couples a new API surface to the core module's stability promise. A separate product lets it incubate and keeps the core small.
* **Depend on swift-argument-parser for `ToolInfo`.** This is simpler to write but adds a package dependency to every client's graph.
* **Result builders or a string DSL for arguments.** These are more flexible but give up the compile-time checking that motivates the feature.
* **Glob in the plugin.** Plugins cannot link library targets, so the logic would be duplicated and untested.
* **Parse `--help` output.** Help text is not machine readable, while `--experimental-dump-help` is.
* **A macro.** A macro cannot see another program's interface, so it cannot generate commands for it.

## Open questions

1. **Throw on failure by default?** It matches most callers' intent, but differs from core `run`.
2. **Naming.** Whether `Command` is too generic a name for a Subprocess-adjacent module. For instance, `Command` collides with `PackagePlugin.Command` in a plugin that imports both modules, where it has to be written `SubprocessCommands.Command`. A name such as `TypedCommand` would avoid that, at the cost of reading heavier in every generated type (`LipoCommand: TypedCommand`). The `run` and `output` extensions also appear on every conforming type, so they can collide with a conformer's own members.
3. **Input and combined-stream variants.** Streaming is supported. Feeding input through an input writer and combining standard error into standard output are not yet exposed on commands.
4. **`FilePath` at call sites (decided).** Using a string literal for a `FilePath` parameter requires `import System` (or `SystemPackage`) in the calling file under `MemberImportVisibility`. Subprocess's own API has the same requirement (`workingDirectory:` and `Executable.path(_:)` take `FilePath`), so typed commands keep `FilePath` and document the import. A `String` overload set would make literals ambiguous, and a wrapper path type or a `@_exported` re-export would add a second path type or an underscored commitment. On non-Apple platforms the client also needs the `SystemPackage` product. Revisit if Subprocess changes how it exposes `FilePath`.
5. **CMake (decided).** The new targets are SwiftPM-only and are not added to the CMake build. That build exists to build the `Subprocess` library for toolchain consumers, `Sources/CMakeLists.txt` lists its targets explicitly so the new directories are already excluded, and the generator and plugin are SwiftPM mechanisms with no role there.
6. **Plugin platforms (limitation).** Only the SwiftPM `BuildToolPlugin` is implemented; targets in an Xcode project are not supported. Conforming to `XcodeBuildToolPlugin` as well is a small follow-up if there is demand.
7. **Enum values and parsing strategies.** Value types are decided: `Int`, `Double`, `Bool`, `Date` (with a format), `UUID`, `URL`, `FilePath`, and any type of the client's own are implemented, as are the `equals` and `joined` spellings. Enums from `allValueStrings` and `parsingStrategy` are not: no tool description in the corpus has enum values or a non-default strategy, so there is nothing to test the generated shape against.
8. **Tool descriptions in version control.** Dumped help can vary by tool version, so should the dump be checked in, and should the generator embed the tool version?
9. **Selecting commands (decided).** The `commands` setting generates only the listed commands of a tool, so a client can use a handful of commands from a large description such as `swift` without generating the rest. Trimming the description itself is still useful for fixtures kept in version control.
10. **Running a subcommand's executable directly.** Generated commands for a driver run the driver with the subcommand as its first argument. Running `swift-build` itself, without that argument, would be a per-subcommand option; nothing needs it yet.
11. **Schema versions (decided).** The configuration and the extension file accept an optional `version` key, currently `1`, so the formats can change later without ambiguity. The `ToolInfo` input already has its own `serializationVersion`.
12. **Secrets in errors (decided).** `CommandError` still carries the whole configuration for callers who need it, but its description never prints the arguments or the environment. A command supplies what the description shows through `invocationSummary`: by default the executable alone, and for generated commands the command, its subcommands, and the names of the options and flags that were set, with no option values and no positional arguments, since those are what can hold secrets.
13. **Diagnostics from failed commands (out of scope).** Standard error is discarded by default and `CommandError` carries no output, so a failure reports only a status. Whether a failure should optionally carry captured standard error is a question for Subprocess's own API, and the answer would apply to typed commands the same way, so this proposal leaves it alone. Today the way to read it is `throwOnFailure: false` with `error: .string(limit:)`.
