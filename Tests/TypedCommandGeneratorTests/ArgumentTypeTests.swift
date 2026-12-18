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

import Foundation
import Testing
import TypedCommandGenerator

private let demoJSON = #"""
    {"serializationVersion": 0,
     "command": {
       "commandName": "demo",
       "arguments": [
         {"kind": "option", "valueName": "jobs", "names": [{"kind": "short", "name": "j"}]},
         {"kind": "option", "valueName": "ratio", "names": [{"kind": "long", "name": "ratio"}]},
         {"kind": "option", "valueName": "strict", "names": [{"kind": "long", "name": "strict"}]},
         {"kind": "option", "valueName": "output", "names": [{"kind": "long", "name": "output"}]},
         {"kind": "option", "valueName": "include_dir", "names": [{"kind": "short", "name": "I"}]},
         {"kind": "positional", "valueName": "count", "isOptional": true}
       ]
     }}
    """#

private let typedExtensions = #"""
    {"arguments": [
      {"path": "jobs", "type": "int"},
      {"path": "ratio", "type": "double"},
      {"path": "strict", "type": "bool"},
      {"path": "output", "style": "equals"},
      {"path": "include_dir", "type": "file", "style": "joined"},
      {"path": "count", "type": "int"}
    ]}
    """#

private func generate(extensions: String) throws -> String {
    let tool = ToolDefinition(
        info: try ToolInfo.decode(from: Data(demoJSON.utf8)),
        extensions: try CommandExtensions.decode(from: Data(extensions.utf8))
    )
    return try generateTypedCommands(for: [tool])
}

private func generate(imports: [String], access: AccessLevel = .public) throws -> String {
    let tool = ToolDefinition(info: try ToolInfo.decode(from: Data(demoJSON.utf8)))
    return try generateTypedCommands(for: [tool], options: GeneratorOptions(access: access, imports: imports))
}

@Suite("Argument types and option spellings")
struct ArgumentTypeTests {
    @Test func valueTypesChangeThePayloadType() throws {
        let source = try generate(extensions: typedExtensions)
        #expect(source.contains("case jobs(Int)"))
        #expect(source.contains("case ratio(Double)"))
        #expect(source.contains("case strict(Bool)"))
        #expect(source.contains("case includeDir(FilePath)"))
        #expect(source.contains("public var count: Int?"))
    }

    @Test func optionStylesChangeTheSpelling() throws {
        let source = try generate(extensions: typedExtensions)
        #expect(source.contains(#"return ["--output=" + String(describing: value)]"#))
        #expect(source.contains(#"return ["-I" + String(describing: value)]"#))
        #expect(source.contains(#"return ["-j", String(describing: value)]"#))
    }

    @Test func withoutAdjustmentsEverythingIsAStringWithSeparateValues() throws {
        let source = try generate(extensions: "{}")
        #expect(source.contains("case jobs(String)"))
        #expect(source.contains(#"return ["-j", String(describing: value)]"#))
    }

    @Test func aTypeThatIsNotADottedIdentifierIsAnError() {
        for type in ["Array<Int>", "Int?", "[String]", "My Type", "", "A..B", ".A", "A.", "1Type", "A-B"] {
            #expect(throws: GeneratorError.invalidArgumentType(command: "demo", path: "jobs", type: type)) {
                try generate(extensions: #"{"arguments": [{"path": "jobs", "type": "\#(type)"}]}"#)
            }
        }
    }

    @Test func anyOtherDottedNameIsEmittedAsItIs() throws {
        let source = try generate(extensions: #"{"arguments": [{"path": "jobs", "type": "MyApp.Level"}]}"#)
        #expect(source.contains("case jobs(MyApp.Level)"))
        #expect(source.contains(#"return ["-j", String(describing: value)]"#))
        #expect(!source.contains("Foundation"))
    }

    @Test func aBuiltinMayBeWrittenInLowercaseOrAsItsSwiftName() throws {
        let names = [
            ("string", "String"), ("String", "String"), ("file", "FilePath"), ("FilePath", "FilePath"),
            ("int", "Int"), ("Int", "Int"), ("double", "Double"), ("Double", "Double"),
            ("bool", "Bool"), ("Bool", "Bool"), ("date", "Date"), ("Date", "Date"),
            ("uuid", "UUID"), ("UUID", "UUID"), ("url", "URL"), ("URL", "URL"),
        ]
        for (name, swiftType) in names {
            let source = try generate(extensions: #"{"arguments": [{"path": "jobs", "type": "\#(name)"}]}"#)
            #expect(source.contains("case jobs(\(swiftType))"), "\(name)")
        }
    }

    @Test func aDateIsWrittenInItsFormatAndNeverWithItsDescription() throws {
        let formats = [
            (#""#, #"return ["-j", value.formatted(.iso8601)]"#),
            (#", "format": "iso8601""#, #"return ["-j", value.formatted(.iso8601)]"#),
            (#", "format": "date""#, #"return ["-j", value.formatted(.iso8601.year().month().day())]"#),
            (#", "format": "unix""#, #"return ["-j", String(Int(value.timeIntervalSince1970))]"#),
        ]
        for (format, expected) in formats {
            let source = try generate(
                extensions: #"{"arguments": [{"path": "jobs", "type": "date"\#(format)}]}"#
            )
            #expect(source.contains(expected), "\(format)")
        }
    }

    @Test func aDatePositionalIsWrittenInItsFormat() throws {
        let source = try generate(
            extensions: #"{"arguments": [{"path": "count", "type": "Date", "format": "unix"}]}"#
        )
        #expect(source.contains("public var count: Date?"))
        #expect(
            source.contains(
                "if let value = self.count { arguments.append(String(Int(value.timeIntervalSince1970))) }"
            )
        )
    }

    @Test func aFormatOnSomethingThatIsNotADateIsAnError() {
        #expect(throws: GeneratorError.formatRequiresADate(command: "demo", path: "jobs")) {
            try generate(extensions: #"{"arguments": [{"path": "jobs", "type": "int", "format": "unix"}]}"#)
        }
        #expect(throws: GeneratorError.formatRequiresADate(command: "demo", path: "output")) {
            try generate(extensions: #"{"arguments": [{"path": "output", "format": "iso8601"}]}"#)
        }
    }

    @Test func anUnknownFormatIsAnErrorThatListsTheChoices() {
        let error = GeneratorError.unknownDateFormat(command: "demo", path: "jobs", format: "rfc3339")
        #expect(throws: error) {
            try generate(extensions: #"{"arguments": [{"path": "jobs", "type": "date", "format": "rfc3339"}]}"#)
        }
        #expect(error.description.contains("iso8601, date, unix"))
    }

    @Test func foundationIsImportedOnlyWhenADateUUIDOrURLIsUsed() throws {
        let plain = try generate(extensions: typedExtensions)
        #expect(!plain.contains("Foundation"))

        for type in ["date", "uuid", "url"] {
            let source = try generate(extensions: #"{"arguments": [{"path": "jobs", "type": "\#(type)"}]}"#)
            #expect(!source.contains("FoundationEssentials"), "\(type)")
            #expect(source.contains("import Foundation"), "\(type)")
            #expect(source.contains("public import Foundation\n"), "\(type)")
        }
    }

    @Test func importsAreEmittedWithTheAccessLevel() throws {
        let publicSource = try generate(imports: ["MyApp"])
        let packageSource = try generate(imports: ["MyApp"], access: .package)
        let internalSource = try generate(imports: ["MyApp"], access: .internal)

        #expect(publicSource.contains("public import MyApp\n"))
        #expect(packageSource.contains("package import MyApp\n"))
        #expect(internalSource.contains("\nimport MyApp\n"))
    }

    @Test func aRepeatedImportIsEmittedOnce() throws {
        let source = try generate(imports: ["MyApp", "MyApp.Support", "MyApp"])

        #expect(source.components(separatedBy: "public import MyApp\n").count == 2)
        #expect(source.contains("public import MyApp.Support\n"))
    }

    @Test func anImportThatIsNotAModuleNameIsAnError() {
        for module in ["", "My App", "A;B", "import X", "A..B"] {
            #expect(throws: GeneratorError.invalidImport(module: module)) {
                try generate(imports: [module])
            }
        }
    }

    @Test func theConfigurationReadsImports() throws {
        let configuration = try GeneratorConfiguration.decode(from: Data(#"{"imports": ["MyApp"]}"#.utf8))
        #expect(configuration.imports == ["MyApp"])
        #expect(try GeneratorConfiguration.decode(from: Data("{}".utf8)).imports == [])
    }

    @Test func anEntryCanSetAFormat() throws {
        let extensions = try CommandExtensions.decode(
            from: Data(#"{"arguments": [{"path": "a", "type": "date", "format": "unix"}]}"#.utf8)
        )
        #expect(extensions.arguments[0].format == "unix")
    }

    @Test func anUnknownStyleIsAnError() {
        #expect(throws: GeneratorError.unknownOptionStyle(command: "demo", path: "output", style: "glued")) {
            try generate(extensions: #"{"arguments": [{"path": "output", "style": "glued"}]}"#)
        }
    }

    @Test func aStyleOnAPositionalIsAnError() {
        #expect(throws: GeneratorError.styleRequiresAnOption(command: "demo", path: "count")) {
            try generate(extensions: #"{"arguments": [{"path": "count", "style": "equals"}]}"#)
        }
    }

    @Test func anEntryCanSetOnlyAStyle() throws {
        let extensions = try CommandExtensions.decode(
            from: Data(#"{"arguments": [{"path": "a", "style": "equals"}]}"#.utf8)
        )
        #expect(extensions.arguments.count == 1)
        #expect(extensions.arguments[0].type == nil)
        #expect(extensions.arguments[0].style == "equals")
    }
}
