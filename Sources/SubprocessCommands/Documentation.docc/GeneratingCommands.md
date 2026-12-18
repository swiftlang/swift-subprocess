# Generating commands from a tool description

Let the `GenerateTypedCommands` plugin write the command types for you from a description of the program.

## Overview

Writing a type for every program and subcommand by hand is tedious. The `GenerateTypedCommands` build-tool plugin generates them from a JSON description of the tool in the format swift-argument-parser produces with `--experimental-dump-help`. Programs that don't use ArgumentParser get a short hand-written file in the same format.

### Apply the plugin

Put the descriptions in a directory of your target, exclude that directory from the target's sources, and apply the plugin:

```swift
.executableTarget(
    name: "Tool",
    dependencies: [
        .product(name: "Subprocess", package: "swift-subprocess"),
        .product(name: "SubprocessCommands", package: "swift-subprocess"),
    ],
    exclude: ["Commands", "subprocess-commands.json"],
    plugins: [.plugin(name: "GenerateTypedCommands", package: "swift-subprocess")]
)
```

For an ArgumentParser-based tool, produce the description with `tool --experimental-dump-help > Sources/Tool/Commands/tool.json`. The plugin regenerates the commands whenever a description or the configuration changes.

Code that passes string literals for `FilePath` parameters of generated commands needs `import System`, or `import SystemPackage` on platforms without the System framework. Subprocess's own API has the same requirement.

### Use the generated types

Each tool becomes a static function on a namespace type, and each subcommand becomes a method on its parent:

```swift
let commit = Commands.git(.workingDir("/repo")).commit(.allowEmpty, .message("initial"))
commit.configuration().arguments  // ["-C", "/repo", "commit", "--allow-empty", "--message", "initial"]
```

Types are named in upper camel case with a `Command` suffix (`diff-index` becomes `DiffIndexCommand`), functions and cases in lower camel case, and Swift keywords are escaped. Flags and options are cases of a nested `Option` enum, passed variadically. Positional arguments are parameters: repeating ones are arrays and optional ones have defaults. The command types have no public initializers and `parent` is a constant, so the factory functions are the one way to build a command, and the helpers behind `configuration()` are internal.

Names come from each argument's value name. swift-argument-parser sets it to the property name unless the author customized it, so an option `--output` whose value name is `file` becomes `.file(...)`; when there is no value name the preferred spelling is used. An `arguments` entry's `name` overrides it (see below). Options are optional cases, so only positional arguments are required parameters: a required option is not enforced at compile time.

### Configure generation

Settings live in `subprocess-commands.json` at the root of the target. Every key is optional, and a key that isn't listed here is an error, so a typo such as `includHidden` can't silently do nothing. A `version` key (currently `1`, and optional) is accepted in this file and in extension files, and any other value is an error, so the formats can change later:

| Key | Meaning |
|---|---|
| `namespace` | The type that namespaces the commands. Defaults to `Commands`. It must be a Swift identifier. A dotted name such as `System.Commands` refers to a type that already exists, so it needs `declareNamespace` set to `false`. |
| `access` | `public` (the default), `package`, or `internal`. |
| `declareNamespace` | Set to `false` if the namespace type is declared elsewhere. |
| `imports` | Modules to import into the generated file, for the custom types an extension file names, such as `["MyApp"]`. Each is imported with the access level of the generated declarations, so `public` generates `public import MyApp`. Each must be a module name, optionally dotted. |
| `includeHidden` | Also generate commands and arguments the tool marks as hidden. Off by default. |
| `include`, `exclude` | Glob patterns, relative to the configuration file, that select which JSON files are tool descriptions. `*` and `?` match within one path component and `**` matches any number of components. `.` components are ignored, so `./Commands/*.json` is the same as `Commands/*.json`. Brackets and braces have no special meaning, and matching is case-sensitive. `exclude` wins. An input outside the configuration file's directory is matched by its absolute path. Without them every JSON file in the target is a candidate. |
| `commands` | Maps a tool name to the dotted command paths to generate, such as `{"swift": ["build", "package.reset"]}`. Selecting a command also generates the commands that contain it, and selecting a container generates everything inside it. A path that matches nothing is an error. A tool's extension file can also list `commands`, which overrides this entry. |

### Exclude JSON that isn't a tool description

Every JSON file in the target is a candidate, so a JSON file that isn't a tool description, such as a test fixture or a resource, fails the build with an error that names the file and suggests excluding it. Exclude it in the configuration:

```json
{ "exclude": ["Resources/**", "**/fixture-*.json"] }
```

The plugin only sees files in the target's own directory. It reads them, and rebuilds when one changes, so a description kept anywhere else isn't picked up.

### Adjust arguments and add conformances

A `<tool>-ext.json` next to `<tool>.json` is read automatically. Like the configuration, it rejects keys it doesn't define:

```json
{
  "arguments": [
    { "path": "--create.archive", "type": "file" },
    { "path": "include_dir", "type": "file", "style": "joined" }
  ]
}
```

An argument is addressed by its dotted path: the raw subcommand names, then the value name. `type` is `string` (the default), `file` (a `FilePath`), `int`, `double`, `bool`, `date`, `uuid`, `url`, or any dotted Swift type name such as `MyApp.Level`. The builtins can also be written as their Swift names (`Date`, `UUID`, `URL`). `format` applies to a `date` only and is `iso8601` (the default), `date`, or `unix`, all in UTC. `style` spells an option's value as `separate` (`--opt value`, the default), `equals` (`--opt=value`), or `joined` (`-Ovalue`), and applies to options only. Commands you can run as written (leaves, and parents with a default subcommand) conform to ``OutputCommand`` automatically. `runnable` and `output` add conformance to ``Command`` or ``OutputCommand`` for other commands, such as a tool that has subcommands and also runs on its own (`.` is the tool itself). A type that isn't a dotted identifier, a format on something that isn't a date, an unknown format, and an unknown style are errors that name the command and the argument.

**Value types.** A value is written on the command line with `String(describing:)`, except a `Date`, which is written in its `format` because its description is not a format any tool reads. A type of your own therefore works when its `description` is the text the tool expects. It must be `Sendable` and `Hashable`, because the generated `Option` enum is, and at least as visible as the generated API: a `package` type can't appear in a `public` command. A type from another module needs that module listed in the configuration's `imports`. `Date`, `UUID` and `URL` make the generated file import Foundation, and nothing else does. The generator only writes the type's name and doesn't check that it exists, so a typo or a missing conformance is reported by the compiler, in the generated file.

`name` gives an argument another Swift name. The generator derives each name from the argument's value name or option name, and reports an error that names the command, the Swift name, and both original spellings when two arguments or subcommands of one command would get the same name. The same happens when a name would clash with something the generated type declares itself: `configuration`, `commandArguments`, `summaryComponents`, `invocationSummary`, `options` (when the command has options), `executable` on the tool, `parent` on a subcommand, and `arguments` and `spelling` among an option's cases. Rename one of the arguments to resolve it:

```json
{ "arguments": [{ "path": "input_file", "name": "legacyInputFile" }] }
```

Subcommands can't be renamed, so leave one of them out with `commands` instead.

The generator also rejects things that can't mean anything instead of ignoring them: an `arguments`, `runnable`, or `output` entry that matches nothing in the tool (usually a typo), a name with no letters or digits, two tools that would declare the same name, and a `commands` selection of a hidden command unless `includeHidden` is set.

An `arguments` entry addresses an argument by its value name (`build.output`) or, for an option or flag, by its spelling (`build.--output`). When both match, the spelling entry wins, and a spelling is the only way to address one of several arguments of a command that share a value name. The error for a name collision prints the path to use.

An option or flag with several long names, such as `--enable-netrc` and `--disable-netrc` (or an alias), gets a case for each. The first keeps the name it always had, and each further long name is a case named from its own spelling (`.disableNetrc`) that writes that spelling, with the same value type and style. Short names do not get cases, and a name that repeats an earlier one (`--help` and `-help`) is dropped.

An extension file can also carry `commands`, a list of the dotted command paths of that tool to generate, with the same meaning as the configuration's `commands`. It overrides the configuration's entry for the tool, so a description can carry its own selection, and an empty list generates only the tool's own command. This is the way to use a handful of commands from a very large description such as `swift` without generating the rest.

### Describe a driver command

Some commands are drivers whose subcommands are separate executables: `swift` hands `swift build` to `swift-build` and `swift package` to `swift-package`. Rather than keep one huge description of the whole tool, give each subcommand a description of its own that you can regenerate whenever the tool changes, and tie them together with a small description of the driver.

Dump each subcommand the way you run it. Going through the driver needs only the driver on `PATH`, and for SwiftPM's subcommands the dump already uses the name the subcommand has under the driver:

```
swift package --experimental-dump-help > Commands/swift-package.json
```

The driver itself isn't an ArgumentParser tool, so its description is written by hand and holds only its own name and abstract:

```json
{ "serializationVersion": 0, "command": { "commandName": "swift", "abstract": "Swift compiler" } }
```

Its extension file, `swift-ext.json`, names the subcommands:

```json
{
  "subcommands": {
    "build": { "file": "swift-build.json" },
    "package": { "file": "swift-package.json" },
    "sdk": { "file": "swift-sdk.json", "abstract": "Manage Swift SDKs" }
  }
}
```

Each key is the name the subcommand has under the driver. It replaces whatever the subcommand's own description calls it, which matters when a dump names itself after its executable, and an entry may also restate the subcommand's `abstract` or `shouldDisplay`. File paths are relative to the driver's description.

The generator composes the descriptions into one before generating anything, so a driver produces exactly what a single description of the whole tree would:

- A subcommand's own extension file (`swift-build-ext.json`) is read automatically, with paths relative to the subcommand's root: `package-path`, not `build.package-path`.
- A file that a driver names is not also generated as a command of its own, even though every JSON file in the target is a candidate.
- A missing or invalid file is reported with the driver's extension file, the subcommand's name, and the file's path. Descriptions that name each other are an error, and a driver's subcommand may itself be a driver.
- A subcommand file must be a `.json` tool description, not an `-ext.json` file, and it must live in the same target as the driver, so that the plugin can read it and rebuild when it changes.
- A driver's entry replaces a subcommand of the same name in the driver's own description, and one file may be named by more than one driver, under the same name or different ones.
- A `commands` selection in a subcommand's extension file is rejected, because a flat list cannot restrict one subcommand while keeping its siblings whole. Put the selection in the driver's own extension file, using paths such as `package.reset`.
- The generated command runs the driver with the subcommand first (`swift build ...`), so `swift-build` does not need to be on `PATH`.

`Tests/GeneratedCommandsTests/Stress` in this repository uses exactly this layout for `swift`.

### What isn't supported yet

Enums generated from an argument's allowed values, and ArgumentParser's parsing strategies, are not generated. No description tried so far uses either, and an argument that uses a non-default parsing strategy is an error, not a silently wrong command line.

The plugin is a SwiftPM build-tool plugin, so targets in an Xcode project can't use it yet.

Dotted command paths, in `commands`, `runnable`, `output`, and argument paths, can't address a command whose own name contains a dot, because there is no escape for it yet. No description tried so far has such a command.

### Run the generator yourself

The plugin runs the `generate-typed-commands` executable. It is an executable target of this package rather than a product, so a package that depends on swift-subprocess can't run it with `swift run`; from a checkout of swift-subprocess you can run it directly:

```
swift run generate-typed-commands --output-file Commands.swift --config subprocess-commands.json tool.json
```

Command-line options such as `--namespace`, `--access`, `--no-namespace-declaration`, and `--include-hidden` override the configuration file. `-h` or `--help` prints the usage, and `--` ends the options, so a file whose name starts with a dash can be an input.

The output file is always written. If the inputs select no tool, for example because a mistyped pattern excludes everything, the generator warns on standard error instead of staying silent.
