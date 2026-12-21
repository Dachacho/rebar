import Foundation
import Testing
@testable import Rebar

private func makeModelDirectory() throws -> URL {
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "rebar-settings-model-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func writeConfig(_ text: String, to url: URL) throws {
    try text.write(to: url, atomically: true, encoding: .utf8)
}

@MainActor
@Test func settingsModelDebouncesWritesAndPreservesComments() async throws {
    let dir = try makeModelDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    let original = """
    version = 1

    # bar section
    [bar]
    height = 28  # note
    """ + "\n"
    try writeConfig(original, to: url)
    let model = SettingsConfigModel(path: url, writeDelay: 0.08, watchingEnabled: false)
    model.setSchema(["bar", "height"], value: .double(30))

    #expect(model.config.bar.height == 30)
    #expect(model.source.contains("height = 30  # note"))
    #expect(try String(contentsOf: url, encoding: .utf8) == original)

    try await Task.sleep(for: .milliseconds(250))
    let written = try String(contentsOf: url, encoding: .utf8)
    #expect(written == "version = 1\n\n# bar section\n[bar]\nheight = 30  # note\n")
}

@MainActor
@Test func settingsModelStopFlushesPendingWrite() throws {
    let dir = try makeModelDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    let model = SettingsConfigModel(path: url, writeDelay: 10, watchingEnabled: false)
    model.setBool(["bar", "blur"], value: false)
    #expect(!FileManager.default.fileExists(atPath: url.path))
    model.stop()
    let written = try String(contentsOf: url, encoding: .utf8)
    #expect(written.contains("blur = false"))
    #expect(try ConfigLoader.load(path: url).bar.blur == false)
}

@MainActor
@Test func settingsModelPicksUpHandEditsWhileOpen() async throws {
    let dir = try makeModelDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    try writeConfig("version = 1\n[modules.clock]\nformat = \"%H:%M\"\n", to: url)
    let model = SettingsConfigModel(path: url, writeDelay: 0.05, watchingEnabled: true)
    model.start()
    defer { model.stop() }
    var changes = 0
    model.onChange = { changes += 1 }
    try await Task.sleep(for: .milliseconds(80))

    try writeConfig("version = 1\n[modules.clock]\nformat = \"%H.%M\"\n", to: url)
    try await Task.sleep(for: .milliseconds(600))
    #expect(model.config.modules.clock.format == "%H.%M")
    #expect(model.error == nil)
    #expect(changes >= 1)
}

@MainActor
@Test func settingsModelInvalidFileDisablesEditingUntilValid() async throws {
    let dir = try makeModelDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    try writeConfig("version = 1\n[bar]\nheight = 28\n", to: url)
    let model = SettingsConfigModel(path: url, writeDelay: 0.05, watchingEnabled: true)
    model.start()
    defer { model.stop() }
    try await Task.sleep(for: .milliseconds(80))

    try writeConfig("version = 1\nnot_a_key = true\n", to: url)
    try await Task.sleep(for: .milliseconds(600))
    #expect(model.error != nil)
    #expect(model.error?.line == 2)
    #expect(model.error?.column == 1)
    #expect(!model.isEditingEnabled)
    let sourceWhileInvalid = model.source
    model.setSchema(["bar", "height"], value: .double(40))
    #expect(model.source == sourceWhileInvalid)
    #expect(model.config.bar.height == 28)

    try writeConfig("version = 1\n[bar]\nheight = 28\n", to: url)
    try await Task.sleep(for: .milliseconds(600))
    #expect(model.error == nil)
    #expect(model.isEditingEnabled)
    model.setSchema(["bar", "height"], value: .double(40))
    #expect(model.config.bar.height == 40)
}

@MainActor
@Test func settingsModelThemeOverridesAndReset() throws {
    let dir = try makeModelDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    try writeConfig("version = 1\ntheme = \"opencode\"\n", to: url)
    let model = SettingsConfigModel(path: url, writeDelay: 10, watchingEnabled: false)
    let pair = ColorPair(dark: RGBA(hex: "#010203") ?? .clear, light: RGBA(hex: "#040506") ?? .clear)
    model.setThemeToken("text", pair: pair)
    #expect(model.source.contains("[themes.opencode]"))
    #expect(model.source.contains("text = { dark = \"#010203\", light = \"#040506\" }"))
    #expect(model.resolved.theme.tokens.text == pair)
    #expect(model.config.themes["opencode"]?.text == pair)

    model.resetThemeToken("text")
    #expect(!model.source.contains("text = "))
    #expect(model.config.themes["opencode"]?.text == nil)
    #expect(model.resolved.theme.tokens.text == ColorPair(
        dark: RGBA(hex: "#fafafa") ?? .clear,
        light: RGBA(hex: "#161616") ?? .clear
    ))
}

@MainActor
@Test func settingsModelLayoutAndRulesAndPrivacy() throws {
    let dir = try makeModelDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    let original = "# top comment\nversion = 1\n\n# layout comment\n[layout]\nleft = [\"workspaces\"]\ncenter = []\nright = [\"clock\"]\n"
    try writeConfig(original, to: url)
    let model = SettingsConfigModel(path: url, writeDelay: 10, watchingEnabled: false)

    model.setLayoutAll(
        left: [.module("clock")],
        center: [.module("now_playing")],
        right: [.group(["cpu", "ram"]), .module("settings")]
    )
    #expect(model.config.layout.left == [.module("clock")])
    #expect(model.config.layout.center == [.module("now_playing")])
    #expect(model.config.layout.right == [.group(["cpu", "ram"]), .module("settings")])
    #expect(model.source.contains("# top comment"))
    #expect(model.source.contains("# layout comment"))
    #expect(model.source.contains("left = [\"clock\"]"))
    #expect(model.source.contains("right = [[\"cpu\", \"ram\"], \"settings\"]"))

    model.setPrivacyAuto(false)
    #expect(model.privacy.auto == false)
    #expect(model.source.contains("[privacy]"))
    #expect(model.source.contains("auto = false"))

    model.addRule()
    #expect(model.rules.count == 1)
    #expect(model.source.contains("[[rules]]"))
    #expect(model.source.contains("when = { power = \"battery\" }"))
    #expect(model.source.contains("hide = [\"cpu\", \"ram\"]"))
    #expect(model.source.contains("# top comment"))

    let edited = ConfigRule(
        when: RuleWhen(display: "external", app: "com.example.App", privacy: true),
        hide: ["wifi"],
        show: ["now_playing"]
    )
    model.updateRule(at: 0, edited)
    #expect(model.rules.count == 1)
    #expect(model.rules[0] == edited)
    #expect(model.source.contains("display = \"external\""))
    #expect(model.source.contains("app = \"com.example.App\""))
    #expect(model.source.contains("privacy = true"))
    #expect(model.source.contains("hide = [\"wifi\"]"))
    #expect(model.source.contains("show = [\"now_playing\"]"))

    model.removeRule(at: 0)
    #expect(model.rules.isEmpty)
    #expect(!model.source.contains("\n[[rules]]"))
    #expect(model.source.contains("# top comment"))
    #expect(model.source.contains("# layout comment"))
    let parsedFinal = try TOMLParser.parse(model.source)
    #expect(ConfigRules.parse(parsedFinal).privacy.auto == false)
}
