import Foundation
import Testing
@testable import Rebar

private func ruleFailure(_ source: String) -> ConfigError? {
    do {
        _ = try ConfigLoader.decode(source)
        return nil
    } catch {
        return error
    }
}

@Test func configLoaderDecodesRulesInOrderWithAllWhenKeys() throws {
    let config = try ConfigLoader.decode("""
    version = 1
    [[rules]]
    when = { power = "battery" }
    hide = ["cpu", "ram"]
    [[rules]]
    when = { power = "ac", display = "builtin", app = "com.apple.Safari", privacy = true }
    hide = ["custom.agent"]
    show = ["cpu", "clock"]
    [[rules]]
    when = { display = "external" }
    show = ["ram"]
    """)
    #expect(config.rules == [
        Rule(when: RuleCondition(power: .battery), hide: ["cpu", "ram"], show: []),
        Rule(
            when: RuleCondition(power: .ac, display: .builtin, app: "com.apple.Safari", privacy: true),
            hide: ["custom.agent"],
            show: ["cpu", "clock"]
        ),
        Rule(when: RuleCondition(display: .external), hide: [], show: ["ram"]),
    ])
}

@Test func configLoaderDecodesRulesWithSeparateWhenTable() throws {
    let config = try ConfigLoader.decode("""
    version = 1
    [[rules]]
    hide = ["wifi"]
    [rules.when]
    power = "ac"
    privacy = false
    """)
    #expect(config.rules == [
        Rule(when: RuleCondition(power: .ac, privacy: false), hide: ["wifi"]),
    ])
}

@Test func configLoaderDecodesCustomModulePrivacyAndLayoutName() throws {
    let config = try ConfigLoader.decode("""
    version = 1
    [layout]
    left = ["clock", "custom.agent"]
    center = []
    right = []
    [modules.custom.agent]
    icon = "sparkles"
    format = "{text} jobs"
    private = true
    color = "#ffffff"
    """)
    #expect(config.layout.left == [.module("clock"), .module("custom.agent")])
    let custom = try #require(config.modules.custom["agent"])
    #expect(custom.format == "{text} jobs")
    #expect(custom.isPrivate)
    #expect(custom.common.icon == "sparkles")
    #expect(custom.common.color == ColorPair(both: RGBA(hex: "#ffffff") ?? .clear))

    let defaultCustom = CustomModuleConfig()
    #expect(defaultCustom.format == "{text}")
    #expect(!defaultCustom.isPrivate)

    let serialized = ConfigSerializer.toTOML(config)
    #expect(try ConfigLoader.decode(serialized) == config)
    #expect(serialized.contains("[modules.custom.agent]"))
    #expect(serialized.contains("private = true"))
}

@Test func configSerializerRoundTripsRules() throws {
    var config = Config()
    config.rules = [
        Rule(
            when: RuleCondition(power: .battery, display: .builtin, app: "com.example.app", privacy: true),
            hide: ["now_playing", "custom.one"],
            show: ["cpu", "custom.two"]
        ),
        Rule(when: RuleCondition(), hide: ["spacer"]),
    ]
    let text = ConfigSerializer.toTOML(config)
    let decoded = try ConfigLoader.decode(text)
    #expect(decoded == config)
    #expect(ConfigSerializer.toTOML(decoded) == text)
    #expect(text.contains("[[rules]]"))
    #expect(text.contains("when = { power = \"battery\", display = \"builtin\", app = \"com.example.app\", privacy = true }"))
    #expect(text.contains("when = {}"))
}

@Test func configLoaderValidatesRules() throws {
    let cases: [(source: String, line: Int, contains: String)] = [
        ("version = 1\nrules = 1\n", 2, "array of tables"),
        ("version = 1\n[[rules]]\nhide = [\"cpu\"]\n", 2, "when"),
        ("version = 1\n[[rules]]\nwhen = {}\nhide = [\"cpu\"]\nbogus = true\n", 5, "bogus"),
        ("version = 1\n[[rules]]\nwhen = { power = \"solar\" }\nhide = [\"cpu\"]\n", 3, "power"),
        ("version = 1\n[[rules]]\nwhen = { display = \"virtual\" }\nhide = [\"cpu\"]\n", 3, "display"),
        ("version = 1\n[[rules]]\nwhen = { app = 3 }\nhide = [\"cpu\"]\n", 3, "app"),
        ("version = 1\n[[rules]]\nwhen = { app = \"\" }\nhide = [\"cpu\"]\n", 3, "app"),
        ("version = 1\n[[rules]]\nwhen = { privacy = \"yes\" }\nhide = [\"cpu\"]\n", 3, "privacy"),
        ("version = 1\n[[rules]]\nwhen = { mood = \"happy\" }\nhide = [\"cpu\"]\n", 3, "mood"),
        ("version = 1\n[[rules]]\nwhen = {}\nhide = \"cpu\"\n", 4, "hide"),
        ("version = 1\n[[rules]]\nwhen = {}\nhide = [\"cpu\", 2]\n", 4, "hide"),
        ("version = 1\n[[rules]]\nwhen = {}\nhide = [\"weather\"]\n", 4, "weather"),
        ("version = 1\n[[rules]]\nwhen = {}\nshow = [\"custom.\"]\n", 4, "custom."),
        ("version = 1\n[modules.custom.agent]\nprivate = \"yes\"\n", 3, "private"),
        ("version = 1\n[modules.custom.agent]\npublic = true\n", 3, "public"),
    ]
    for testCase in cases {
        let error = try #require(ruleFailure(testCase.source), "\(testCase.source)")
        #expect(error.kind == .validation)
        #expect(error.line == testCase.line, "\(testCase.source)")
        #expect(error.message.contains(testCase.contains), "\(testCase.source): \(error.message)")
    }

    let ok = try ConfigLoader.decode("""
    version = 1
    [[rules]]
    when = {}
    hide = ["custom.agent", "spacer"]
    show = []
    """)
    #expect(ok.rules.count == 1)
    #expect(ok.rules[0].when == RuleCondition())
}
