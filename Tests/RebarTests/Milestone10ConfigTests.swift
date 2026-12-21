import Foundation
import Testing
@testable import Rebar

private func m10DecodeFailure(_ source: String) -> ConfigError? {
    do {
        _ = try ConfigLoader.decode(source)
        return nil
    } catch {
        return error
    }
}

@Test func m10ConfigDecodesNewModulesAndCustomSlots() throws {
    let config = try ConfigLoader.decode("""
    version = 1
    [layout]
    left = ["custom.git", "clock"]
    right = ["keyboard", "focus", "custom.battery"]

    [modules.focus]
    enabled = true
    color = "#112233"

    [modules.keyboard]
    format = "{name}"
    hide_when_single = false
    icon = "keyboard"

    [modules.custom.git]
    icon = "arrow.triangle.branch"
    format = "git {text}"
    private = true
    color = "#abcdef"

    [modules.custom.battery]
    format = "{text}%"
    padding_x = 4
    """)

    #expect(config.modules.focus.enabled)
    #expect(config.modules.focus.common.color == ColorPair(both: RGBA(hex: "#112233") ?? .clear))
    #expect(config.modules.keyboard.format == "{name}")
    #expect(!config.modules.keyboard.hideWhenSingle)
    #expect(config.modules.keyboard.common.icon == "keyboard")

    let git = try #require(config.modules.custom["git"])
    #expect(git.format == "git {text}")
    #expect(git.isPrivate)
    #expect(git.common.icon == "arrow.triangle.branch")
    #expect(git.common.color == ColorPair(both: RGBA(hex: "#abcdef") ?? .clear))

    let battery = try #require(config.modules.custom["battery"])
    #expect(battery.format == "{text}%")
    #expect(!battery.isPrivate)
    #expect(battery.common.paddingX == 4)

    #expect(config.layout.left == [.module("custom.git"), .module("clock")])
    #expect(config.layout.right == [.module("keyboard"), .module("focus"), .module("custom.battery")])
}

@Test func m10ConfigDefaultsForFocusKeyboardAndCustom() throws {
    let config = try ConfigLoader.decode("version = 1\n")
    #expect(!config.modules.focus.enabled)
    #expect(config.modules.focus.common == CommonModuleConfig())
    #expect(config.modules.keyboard.format == "{short}")
    #expect(config.modules.keyboard.hideWhenSingle)
    #expect(config.modules.custom.isEmpty)
    #expect(config.layout.right.contains(.module("keyboard")))
    #expect(config.layout.right.contains(.module("focus")))
    let right = config.layout.right.map { $0.names }.flatMap { $0 }
    let keyboard = try #require(right.firstIndex(of: "keyboard"))
    let focus = try #require(right.firstIndex(of: "focus"))
    let wifi = try #require(right.firstIndex(of: "wifi"))
    #expect(keyboard < focus)
    #expect(focus < wifi)
}

@Test func m10ConfigValidatesNewKeysAndCustomIDs() throws {
    let failures: [(source: String, line: Int, message: String)] = [
        ("version = 1\n[modules.focus]\nenabled = \"yes\"\n", 3, "enabled"),
        ("version = 1\n[modules.keyboard]\nformat = 3\n", 3, "format"),
        ("version = 1\n[modules.keyboard]\nhide_when_single = 1\n", 3, "hide_when_single"),
        ("version = 1\n[modules.custom.git]\nprivate = \"no\"\n", 3, "private"),
        ("version = 1\n[modules.custom.git]\nbogus = true\n", 3, "bogus"),
        ("version = 1\n[modules.custom.git]\nformat = 4\n", 3, "format"),
        ("version = 1\n[modules.custom.\"bad id\"]\nformat = \"{text}\"\n", 2, "invalid custom module id"),
        ("version = 1\n[modules.custom.\"bad.id\"]\nformat = \"{text}\"\n", 2, "invalid custom module id"),
        ("version = 1\n[modules.custom.\"\"]\nformat = \"{text}\"\n", 2, "invalid custom module id"),
        ("version = 1\n[layout]\nright = [\"custom.nope\"]\n", 3, "custom.nope"),
        ("version = 1\n[modules.custom.git]\nformat = \"{text}\"\n[layout]\nright = [\"custom.other\"]\n", 5, "custom.other"),
        ("version = 1\n[layout]\nleft = [\"custom.git\", \"custom.git\"]\n[modules.custom.git]\nformat = \"{text}\"\n", 3, "duplicate"),
        ("version = 1\n[modules]\ncustom = 5\n", 3, "modules.custom"),
    ]
    for testCase in failures {
        let error = try #require(m10DecodeFailure(testCase.source), "\(testCase.source)")
        #expect(error.kind == .validation, "\(testCase.source)")
        #expect(error.line == testCase.line, "\(testCase.source)")
        #expect(error.message.contains(testCase.message), "\(testCase.source): \(error.message)")
    }
}

@Test func m10CustomIDValidation() {
    for valid in ["git", "a", "status_1", "my-slot", "A1", String(repeating: "a", count: 64)] {
        #expect(CustomModuleID.isValid(valid), "\(valid)")
    }
    for invalid in ["", " bad", "bad.id", "bad id", "_lead", "-lead", "bad/slash", String(repeating: "a", count: 65)] {
        #expect(!CustomModuleID.isValid(invalid), "\(invalid)")
    }
}

@Test func m10SerializerRoundTripsNewModules() throws {
    let defaults = ConfigSerializer.toTOML(Config())
    #expect(defaults.contains("[modules.focus]"))
    #expect(defaults.contains("[modules.keyboard]"))
    #expect(try ConfigLoader.decode(defaults) == Config())
    #expect(ConfigSerializer.toTOML(try ConfigLoader.decode(defaults)) == defaults)

    var config = Config()
    config.modules.focus.enabled = true
    config.modules.focus.common.icon = "moon.stars.fill"
    config.modules.keyboard.format = "{name}"
    config.modules.keyboard.hideWhenSingle = false
    config.modules.custom["git"] = CustomModuleConfig(
        format: "git {text}",
        isPrivate: true,
        common: CommonModuleConfig(icon: "arrow.triangle.branch", paddingX: 4)
    )
    config.modules.custom["battery"] = CustomModuleConfig()
    config.layout.left = [.module("custom.git"), .module("custom.battery")]

    let text = ConfigSerializer.toTOML(config)
    #expect(text.contains("[modules.custom.git]"))
    #expect(text.contains("[modules.custom.battery]"))
    #expect(text.contains("private = true"))
    #expect(text.contains("format = \"git {text}\""))
    let decoded = try ConfigLoader.decode(text)
    #expect(decoded == config)
    #expect(ConfigSerializer.toTOML(decoded) == text)
}

@Test func m10SpecExampleCopyHasNewModules() throws {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "SPEC.md")
    let spec = try String(contentsOf: url, encoding: .utf8)
    let section = try #require(spec.range(of: "### 6.1"))
    let remainder = spec[section.upperBound...]
    let blockStart = try #require(remainder.range(of: "```toml\n"))
    let afterStart = remainder[blockStart.upperBound...]
    let blockEnd = try #require(afterStart.range(of: "```"))
    let toml = String(afterStart[..<blockEnd.lowerBound])
    let config = try ConfigLoader.decode(toml)
    #expect(!config.modules.focus.enabled)
    #expect(config.modules.keyboard.format == "{short}")
    #expect(config.layout.right.contains(.module("keyboard")))
    #expect(config.layout.right.contains(.module("focus")))
}
