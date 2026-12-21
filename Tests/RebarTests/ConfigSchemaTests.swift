import Testing
@testable import Rebar

private func schemaDecodeFailure(_ source: String) -> ConfigError? {
    do {
        _ = try ConfigLoader.decode(source)
        return nil
    } catch {
        return error
    }
}

private func layoutValue(for keyName: String) -> String {
    switch keyName {
    case "left": return "[\"workspaces\"]"
    case "center": return "[\"now_playing\"]"
    default: return "[\"clock\"]"
    }
}

private func schemaSource(for key: ConfigKey, assignment: String) -> String {
    switch key.section {
    case .root:
        if key.name == "version" { return assignment + "\n" }
        return "version = 1\n" + assignment + "\n"
    case .bar:
        return "version = 1\n[bar]\n" + assignment + "\n"
    case .pill:
        return "version = 1\n[pill]\n" + assignment + "\n"
    case .layout:
        var lines = ["version = 1", "[layout]"]
        for layoutKey in ConfigSchema.keys(in: .layout) {
            if layoutKey.name == key.name {
                lines.append(assignment)
            } else {
                lines.append("\(layoutKey.name) = \(layoutValue(for: layoutKey.name))")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    case .module(let name):
        return "version = 1\n[modules.\(name)]\n" + assignment + "\n"
    case .themeToken:
        return "version = 1\ntheme = \"mine\"\n[themes.mine]\n" + assignment + "\n"
    }
}

private func validSchemaAssignment(for key: ConfigKey) -> String {
    switch key.type {
    case .string:
        if key.name == "theme" { return "\"opencode\"" }
        if key.name == "on_click" { return "\"default\"" }
        return "\"x\""
    case .bool:
        return "false"
    case .int:
        return "1"
    case .double:
        return "1.5"
    case .stringArray:
        return "[\"x\"]"
    case .color:
        return "\"#112233\""
    case .layout:
        return layoutValue(for: key.name)
    case .enumeration(let options):
        return "\"\(options.last ?? "")\""
    case .boolOrString:
        return "\"app.fill\""
    case .boolOrEnumeration(let options):
        return "\"\(options.first ?? "")\""
    }
}

private func invalidSchemaAssignments(for key: ConfigKey) -> [String] {
    switch key.type {
    case .string:
        return ["123"]
    case .bool:
        return ["\"yes\""]
    case .int:
        var values = ["\"nope\""]
        switch key.range {
        case .atLeast(let lower): values.append("\(lower - 1)")
        case .exactly(let expected): values.append("\(expected + 1)")
        case .positive: values.append("0")
        case .nonNegative: values.append("-1")
        case .percentage: values.append("101")
        case .any: break
        }
        return values
    case .double:
        var values = ["\"nope\""]
        switch key.range {
        case .positive: values.append("0")
        case .nonNegative: values.append("-1")
        case .percentage: values.append("101")
        case .atLeast(let lower): values.append("\(lower - 1)")
        case .exactly(let expected): values.append("\(expected + 1)")
        case .any: break
        }
        return values
    case .stringArray:
        return ["\"not-an-array\""]
    case .color:
        return ["\"#fff\""]
    case .layout:
        return ["\"clock\""]
    case .enumeration:
        return ["\"__invalid__\"", "1"]
    case .boolOrString:
        return ["3"]
    case .boolOrEnumeration:
        return ["1", "\"__invalid__\""]
    }
}

@Test func configSchemaDefaultsMatchDefaultConfig() {
    let config = Config()
    for key in ConfigSchema.keys where key.section != .themeToken {
        #expect(key.value(in: config) == key.defaultValue, "default mismatch for \(key.path)")
    }
}

@Test func configSchemaPathsAreUniqueAndWellFormed() {
    var paths = Set<String>()
    for key in ConfigSchema.keys {
        #expect(paths.insert(key.path).inserted, "duplicate schema path \(key.path)")
        #expect(key.path.hasSuffix(key.name), "path \(key.path) should end with \(key.name)")
        if key.section != .themeToken {
            #expect(key.get != nil, "missing getter for \(key.path)")
            #expect(key.set != nil, "missing setter for \(key.path)")
        }
        if key.section == .themeToken {
            #expect(key.type == .color)
            #expect(key.defaultValue == nil)
        }
    }
    #expect(ConfigSchema.builtInThemes == ["system", "opencode", "carbonfox"])
    #expect(ConfigSchema.rootTableNames.isSuperset(of: ["bar", "pill", "layout", "modules", "themes"]))
}

@Test func configSchemaEveryKeyAcceptsValidAndRejectsInvalidValues() throws {
    for key in ConfigSchema.keys {
        let valid = schemaSource(for: key, assignment: "\(key.name) = \(validSchemaAssignment(for: key))")
        do {
            _ = try ConfigLoader.decode(valid)
        } catch {
            Issue.record("valid value rejected for \(key.path): \(error)")
        }

        for assignment in invalidSchemaAssignments(for: key) {
            let source = schemaSource(for: key, assignment: "\(key.name) = \(assignment)")
            let error = try #require(schemaDecodeFailure(source), "\(key.path) accepted \(assignment)")
            #expect(error.kind == .validation, "\(key.path) = \(assignment)")
            #expect(error.line != nil, "\(key.path) = \(assignment)")
            #expect(error.column != nil, "\(key.path) = \(assignment)")
            #expect(error.message.contains(key.name), "\(key.path) = \(assignment): \(error.message)")
        }
    }
}

@Test func configSchemaThemeTokensAllDecodeAndRejectBadColors() throws {
    for key in ConfigSchema.themeTokenKeys {
        let valid = schemaSource(for: key, assignment: "\(key.name) = \"#112233\"")
        let config = try ConfigLoader.decode(valid)
        let override = try #require(config.themes["mine"])
        #expect(override.color(forToken: key.name) == ColorPair(both: RGBA(hex: "#112233") ?? .clear))
        let invalid = schemaSource(for: key, assignment: "\(key.name) = \"nope\"")
        let error = try #require(schemaDecodeFailure(invalid))
        #expect(error.kind == .validation)
        #expect(error.line == 4)
    }
    let both = try ConfigLoader.decode("""
    version = 1
    theme = "mine"
    [themes.mine]
    pill_bg_hover = "#111111"
    pill_bg_selected = "#222222"
    """)
    #expect(both.themes["mine"]?.pillBgSelected == ColorPair(both: RGBA(hex: "#222222") ?? .clear))
}

@Test func configSchemaSerializerCoversEveryDefaultKey() throws {
    let defaultText = ConfigSerializer.toTOML(Config())
    for key in ConfigSchema.keys where key.section != .themeToken {
        guard let value = key.defaultValue else { continue }
        #expect(defaultText.contains("\(key.name) = \(ConfigTOML.value(value))"), "missing \(key.path)")
    }
    #expect(try ConfigLoader.decode(defaultText) == Config())
}
