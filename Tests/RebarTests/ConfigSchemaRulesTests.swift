import Foundation
import Testing
@testable import Rebar

private func decodeFailure(_ source: String) -> ConfigError? {
    do {
        _ = try ConfigLoader.decode(source)
        return nil
    } catch {
        return error
    }
}

@Test func configSchemaPathsAreUniqueAndCoverCoreKeys() throws {
    let paths = ConfigSchema.keys.map(\.dottedPath)
    #expect(Set(paths).count == paths.count)
    for path in [
        ["version"], ["theme"], ["appearance"], ["bar", "height"], ["bar", "blur"],
        ["pill", "radius"], ["layout", "left"], ["modules", "clock", "format"],
        ["modules", "workspaces", "max_icons"], ["modules", "wifi", "show"],
        ["modules", "settings", "hidden"], ["privacy", "auto"],
    ] {
        #expect(ConfigSchema.key(at: path) != nil, "missing \(path.joined(separator: "."))")
    }
    #expect(ConfigSchema.moduleNames.contains("settings"))
    #expect(ConfigSchema.themeTokenNames.count == 15)
    #expect(ConfigSchema.tableDoc(["privacy"]) != nil)
    #expect(ConfigSchema.tableDoc(["rules"]) != nil)
    #expect(ConfigSchema.keys.contains { $0.kind == .bool })
    #expect(ConfigSchema.keys.contains { $0.kind == .int || $0.kind == .double })
    #expect(ConfigSchema.keys.contains { $0.kind == .enumeration(["auto", "dark", "light"]) })
    #expect(ConfigSchema.keys.contains { $0.kind == .string })
    #expect(ConfigSchema.keys.contains { $0.kind == .stringArray })
    #expect(ConfigSchema.keys.contains { $0.kind == .color })
}

@Test func configSchemaDefaultsMatchConfigDefaults() throws {
    let config = Config()
    func intDefault(_ path: [String]) -> Int? {
        if case .int(let value)? = ConfigSchema.key(at: path)?.defaultValue { return value }
        return nil
    }
    func doubleDefault(_ path: [String]) -> Double? {
        if case .double(let value)? = ConfigSchema.key(at: path)?.defaultValue { return value }
        return nil
    }
    func stringDefault(_ path: [String]) -> String? {
        if case .string(let value)? = ConfigSchema.key(at: path)?.defaultValue { return value }
        return nil
    }
    #expect(intDefault(["version"]) == config.version)
    #expect(stringDefault(["theme"]) == config.theme)
    #expect(doubleDefault(["bar", "height"]) == config.bar.height)
    #expect(doubleDefault(["bar", "font_size"]) == config.bar.fontSize)
    #expect(doubleDefault(["pill", "radius"]) == config.pill.radius)
    #expect(stringDefault(["modules", "clock", "format"]) == config.modules.clock.format)
    #expect(stringDefault(["modules", "battery", "format"]) == config.modules.battery.format)
    #expect(intDefault(["modules", "now_playing", "max_chars"]) == config.modules.nowPlaying.maxChars)
}

@Test func configValidatorAcceptsRulesAndPrivacy() throws {
    let config = try ConfigLoader.decode("""
    version = 1
    [privacy]
    auto = false
    [[rules]]
    when = { power = "battery", display = "builtin", app = "com.example.App", privacy = true }
    hide = ["cpu", "ram"]
    [[rules]]
    when = { privacy = false }
    show = ["now_playing"]
    """)
    #expect(config.version == 1)
    let root = try TOMLParser.parse("""
    version = 1
    [privacy]
    auto = false
    [[rules]]
    when = { power = "battery" }
    hide = ["cpu", "ram"]
    [[rules]]
    when = { display = "external" }
    show = ["wifi"]
    """)
    let parsed = ConfigRules.parse(root)
    #expect(parsed.privacy.auto == false)
    #expect(parsed.rules.count == 2)
    #expect(parsed.rules[0].when.power == "battery")
    #expect(parsed.rules[0].hide == ["cpu", "ram"])
    #expect(parsed.rules[1].when.display == "external")
    #expect(parsed.rules[1].show == ["wifi"])
    #expect(ConfigRules.parse(try TOMLParser.parse("version = 1\n")).privacy.auto == true)
}

@Test func configValidatorRejectsInvalidRulesAndPrivacy() throws {
    let cases: [(source: String, contains: String)] = [
        ("version = 1\n[privacy]\nauto = \"yes\"\n", "auto"),
        ("version = 1\n[privacy]\nunknown = true\n", "unknown"),
        ("version = 1\n[rules]\nwhen = {}\n", "rules must be an array"),
        ("version = 1\n[[rules]]\nwhen = \"battery\"\n", "when"),
        ("version = 1\n[[rules]]\nwhen = { power = \"solar\" }\n", "power"),
        ("version = 1\n[[rules]]\nwhen = { display = \"tv\" }\n", "display"),
        ("version = 1\n[[rules]]\nwhen = { app = true }\n", "app"),
        ("version = 1\n[[rules]]\nwhen = { privacy = \"on\" }\n", "privacy"),
        ("version = 1\n[[rules]]\nhide = [\"nope\"]\n", "nope"),
        ("version = 1\n[[rules]]\nbogus = []\n", "bogus"),
    ]
    for testCase in cases {
        let error = try #require(decodeFailure(testCase.source), "\(testCase.source)")
        #expect(error.kind == .validation, "\(testCase.source)")
        #expect(error.message.contains(testCase.contains), "\(error.message) missing '\(testCase.contains)'")
    }
    for bad in [
        "version = 1\n[privacy]\nauto = true\n[rules]\nwhen = {}\n",
    ] {
        let error = try #require(decodeFailure(bad))
        #expect(error.kind == .validation || error.kind == .syntax)
    }
}

@Test func settingsModuleDecodesAndSerializes() throws {
    let config = try ConfigLoader.decode("""
    version = 1
    [layout]
    left = []
    center = []
    right = ["clock", "settings"]
    [modules.settings]
    hidden = false
    icon = "gearshape"
    """)
    #expect(config.layout.right == [.module("clock"), .module("settings")])
    #expect(config.modules.settings.common.icon == "gearshape")
    let serialized = ConfigSerializer.toTOML(config)
    #expect(serialized.contains("[modules.settings]"))
    #expect(try ConfigLoader.decode(serialized) == config)
}

@Test func rulesInlineWhenAndFieldsRoundTrip() throws {
    let rule = ConfigRule(
        when: RuleWhen(power: "ac", display: "external", app: "com.example.App", privacy: true),
        hide: ["cpu"],
        show: ["clock", "settings"]
    )
    let inline = ConfigRules.inlineWhen(rule.when)
    #expect(inline == "{ power = \"ac\", display = \"external\", app = \"com.example.App\", privacy = true }")
    #expect(ConfigRules.inlineWhen(RuleWhen()) == "{}")
    let fields = ConfigRules.fields(for: rule)
    #expect(fields.map(\.key) == ["when", "hide", "show"])
    #expect(fields[1].rawValue == "[\"cpu\"]")
}
