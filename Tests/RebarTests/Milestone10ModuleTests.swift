import Foundation
import Testing
@testable import Rebar

private let m10Display = DisplayInfo(uuid: "M10", name: "Built-in", isMain: true)
private let m10Now = Date(timeIntervalSince1970: 1_800_000_000)

@MainActor
private func m10Context(
    config: Config = Config(),
    state: BarState = BarState(),
    appearance: ColorAppearance = .dark
) -> ModuleContext {
    ModuleContext(
        config: config,
        resolved: config.resolve(),
        state: state,
        now: m10Now,
        appearance: appearance,
        display: m10Display
    )
}

private func m10Symbol(_ element: RenderElement?) -> (name: String, color: ColorPair, size: Double)? {
    guard let element, case .symbol(let name, let size, let color) = element.content else { return nil }
    return (name, color, size)
}

private func m10Text(_ element: RenderElement?) -> (text: String, color: ColorPair)? {
    guard let element, case .text(let string, _, let color) = element.content else { return nil }
    return (string, color)
}

// MARK: - Focus

@MainActor
@Test func m10FocusModuleShowsActiveFocusAndHidesWhenOffOrDisabled() {
    let state = BarState(focus: FocusInfo(modeIdentifier: "com.apple.focus.work", name: "Work", symbol: "briefcase.fill"))
    let defaultContext = m10Context(state: state)
    #expect(FocusModule.render(defaultContext).isEmpty) // off by default

    var config = Config()
    config.modules.focus.enabled = true
    let ctx = m10Context(config: config, state: state)
    let elements = FocusModule.render(ctx)
    #expect(elements.count == 1)
    let icon = m10Symbol(elements.first)
    #expect(icon?.name == "briefcase.fill")
    #expect(icon?.color == ctx.tokens.textMuted)
    #expect(icon?.size == ctx.resolved.bar.iconSize)

    #expect(FocusModule.render(m10Context(config: config, state: BarState())).isEmpty)

    let noSymbolState = BarState(focus: FocusInfo(modeIdentifier: "com.apple.donotdisturb.mode.default", name: "Do Not Disturb", symbol: nil))
    #expect(m10Symbol(FocusModule.render(m10Context(config: config, state: noSymbolState)).first)?.name == "moon.fill")

    config.modules.focus.common.icon = "moon.stars.fill"
    #expect(m10Symbol(FocusModule.render(m10Context(config: config, state: noSymbolState)).first)?.name == "moon.stars.fill")

    config.modules.focus.common.hidden = true
    #expect(FocusModule.render(m10Context(config: config, state: state)).isEmpty)
}

@MainActor
@Test func m10FocusEngineDispatches() {
    var config = Config()
    config.modules.focus.enabled = true
    let state = BarState(focus: FocusInfo(modeIdentifier: "x", name: nil, symbol: nil))
    let elements = ModuleEngine.render(name: "focus", context: m10Context(config: config, state: state))
    #expect(m10Symbol(elements.first)?.name == "moon.fill")
}

// MARK: - Keyboard

@MainActor
@Test func m10KeyboardModuleFormatsShortAndName() {
    let info = KeyboardInfo(shortName: "RU", name: "Russian", enabledCount: 2)
    var config = Config()
    config.modules.keyboard.format = "{name} ({short})"
    let state = BarState(keyboard: info)
    let ctx = m10Context(config: config, state: state)
    let elements = KeyboardModule.render(ctx)
    #expect(elements.count == 1)
    #expect(m10Text(elements.first)?.text == "Russian (RU)")
    #expect(m10Text(elements.first)?.color == ctx.tokens.text)

    config.modules.keyboard.format = "{short}"
    #expect(m10Text(KeyboardModule.render(m10Context(config: config, state: state)).first)?.text == "RU")
    #expect(KeyboardModule.render(m10Context(config: config, state: BarState())).isEmpty)

    config.modules.keyboard.common.hidden = true
    #expect(KeyboardModule.render(m10Context(config: config, state: state)).isEmpty)
}

@MainActor
@Test func m10KeyboardHidesWhenSingleSource() {
    let single = BarState(keyboard: KeyboardInfo(shortName: "ABC", name: "ABC", enabledCount: 1))
    let multiple = BarState(keyboard: KeyboardInfo(shortName: "RU", name: "Russian", enabledCount: 2))
    let defaultConfig = Config()
    #expect(KeyboardModule.render(m10Context(config: defaultConfig, state: single)).isEmpty)
    #expect(KeyboardModule.render(m10Context(config: defaultConfig, state: multiple)).count == 1)

    var config = Config()
    config.modules.keyboard.hideWhenSingle = false
    #expect(KeyboardModule.render(m10Context(config: config, state: single)).count == 1)
}

@MainActor
@Test func m10KeyboardEngineDispatches() {
    let state = BarState(keyboard: KeyboardInfo(shortName: "US", name: "U.S.", enabledCount: 2))
    let elements = ModuleEngine.render(name: "keyboard", context: m10Context(state: state))
    #expect(m10Text(elements.first)?.text == "US")
}

@Test func m10KeyboardShortNameRules() {
    #expect(KeyboardSource.shortName(name: "U.S.", sourceID: "com.apple.keylayout.US", languages: ["en"]) == "US")
    #expect(KeyboardSource.shortName(name: "ABC", sourceID: "com.apple.keylayout.ABC", languages: ["en"]) == "ABC")
    #expect(KeyboardSource.shortName(name: "Russian", sourceID: "com.apple.keylayout.Russian", languages: ["ru"]) == "RU")
    #expect(KeyboardSource.shortName(name: "Georgian – QWERTY", sourceID: "com.apple.keylayout.Georgian-QWERTY", languages: ["ka"]) == "KA")
    #expect(KeyboardSource.shortName(name: "British", sourceID: "com.apple.keylayout.British", languages: ["en-GB"]) == "EN")
    #expect(KeyboardSource.shortName(name: "ABC", sourceID: "com.apple.keylayout.US", languages: ["en"]) == "ABC")
    #expect(KeyboardSource.shortName(name: "", sourceID: "com.apple.keylayout.US", languages: []) == "US")
    #expect(KeyboardSource.shortName(name: "Unknown", sourceID: "com.apple.keylayout.Unknown", languages: []) == "UNK")
}

@Test func m10KeyboardSourceReadsCurrentInputSource() {
    let info = KeyboardSource.readCurrent()
    #expect(info != nil)
    if let info {
        #expect(!info.shortName.isEmpty)
        #expect(!info.name.isEmpty)
        #expect(info.enabledCount >= 1)
    }
}

// MARK: - Custom modules

@MainActor
@Test func m10CustomModuleRendersPushedValues() {
    var config = Config()
    config.modules.custom["git"] = CustomModuleConfig(
        format: "git {text}",
        isPrivate: true,
        common: CommonModuleConfig(icon: "arrow.triangle.branch")
    )
    var state = BarState()
    state.custom["git"] = CustomModuleValue(text: "main", icon: nil, color: nil, hidden: false)
    let ctx = m10Context(config: config, state: state)
    let elements = ModuleEngine.render(name: "custom.git", context: ctx)
    #expect(elements.count == 2)
    #expect(m10Symbol(elements.first)?.name == "arrow.triangle.branch")
    #expect(m10Text(elements.last)?.text == "git main")

    // Pushed icon overrides the declared default icon; pushed color overrides text and icon.
    state.custom["git"]?.icon = "terminal.fill"
    state.custom["git"]?.color = .token(.accent)
    let styled = ModuleEngine.render(name: "custom.git", context: m10Context(config: config, state: state))
    #expect(m10Symbol(styled.first)?.name == "terminal.fill")
    #expect(m10Symbol(styled.first)?.color == ctx.tokens.accent)
    #expect(m10Text(styled.last)?.color == ctx.tokens.accent)

    // Hex color and named roles.
    for (token, expected) in [
        (CustomColor.token(.text), ctx.tokens.text),
        (CustomColor.token(.muted), ctx.tokens.textMuted),
        (CustomColor.token(.faint), ctx.tokens.textFaint),
        (CustomColor.token(.warning), ctx.tokens.warning),
        (CustomColor.token(.danger), ctx.tokens.danger),
    ] {
        #expect(token.resolve(ctx.tokens) == expected)
    }
    let hex = CustomColor(raw: "#112233")
    #expect(hex?.resolve(ctx.tokens) == ColorPair(both: RGBA(hex: "#112233") ?? .clear))
    #expect(CustomColor(raw: "#fff") == nil)
    #expect(CustomColor(raw: "blue") == nil)
}

@MainActor
@Test func m10CustomModuleHidesAndEdgeCases() {
    var config = Config()
    config.modules.custom["status"] = CustomModuleConfig()
    var state = BarState()
    let ctx = m10Context(config: config, state: state)
    #expect(CustomModule.render(id: "missing", context: ctx).isEmpty)
    #expect(CustomModule.render(id: "status", context: ctx).isEmpty) // no text or icon yet

    state.custom["status"] = CustomModuleValue(text: "idle")
    #expect(m10Text(CustomModule.render(id: "status", context: m10Context(config: config, state: state)).first)?.text == "idle")

    state.custom["status"]?.hidden = true
    #expect(CustomModule.render(id: "status", context: m10Context(config: config, state: state)).isEmpty)

    state.custom["status"] = CustomModuleValue(text: "", hidden: false)
    config.modules.custom["status"]?.format = "OFFLINE"
    #expect(m10Text(CustomModule.render(id: "status", context: m10Context(config: config, state: state)).first)?.text == "OFFLINE")

    config.modules.custom["status"]?.common.hidden = true
    #expect(CustomModule.render(id: "status", context: m10Context(config: config, state: state)).isEmpty)
}

@Test func m10ValuePatchAppliesPartialUpdates() throws {
    let original = CustomModuleValue(text: "main", icon: "git", color: .token(.muted), hidden: false)
    let unchanged = CustomValuePatch().apply(to: original)
    #expect(unchanged == original)

    let next = CustomValuePatch(text: "dev", hidden: true).apply(to: original)
    #expect(next.text == "dev")
    #expect(next.icon == "git")
    #expect(next.color == .token(.muted))
    #expect(next.hidden)

    let cleared = CustomValuePatch(icon: "", color: .clear).apply(to: next)
    #expect(cleared.color == nil)
    #expect(cleared.icon == "")
    #expect(cleared.text == "dev")

    let hex = try #require(CustomColor(raw: "#a1b2c3"))
    #expect(hex.rawValue == "#a1b2c3")
    #expect(CustomValuePatch(color: .set(hex)).apply(to: cleared).color == hex)
}

// MARK: - Focus reader

@Test func m10FocusReaderParsesActiveModeAndSymbol() throws {
    let assertions = Data("""
    {"data":[{"storeAssertionRecords":[
      {"assertionDetails":{"assertionDetailsModeIdentifier":"com.apple.focus.work"},"assertionStartDateTimestamp":200},
      {"assertionDetails":{"assertionDetailsModeIdentifier":"com.apple.donotdisturb.mode.default"},"assertionStartDateTimestamp":100}
    ]}]}
    """.utf8)
    let modes = Data("""
    {"data":[{"modeConfigurations":{
      "com.apple.focus.work":{"mode":{"identifier":"uuid","modeIdentifier":"com.apple.focus.work","name":"Work","symbolImageName":"briefcase.fill"}}
    }}]}
    """.utf8)
    let info = FocusReader.parse(assertionsData: assertions, modeConfigurationsData: modes)
    #expect(info == FocusInfo(modeIdentifier: "com.apple.focus.work", name: "Work", symbol: "briefcase.fill"))

    let off = Data("""
    {"data":[{"storeAssertionRecords":[],"storeInvalidationRecords":[{"x":1}]}]}
    """.utf8)
    #expect(FocusReader.parse(assertionsData: off, modeConfigurationsData: modes) == nil)
    #expect(FocusReader.parse(assertionsData: Data("not json".utf8), modeConfigurationsData: nil) == nil)
    #expect(FocusReader.parse(assertionsData: Data("{}".utf8), modeConfigurationsData: nil) == nil)

    let missingConfig = Data("""
    {"data":[{"storeAssertionRecords":[{"assertionDetails":{"assertionDetailsModeIdentifier":"com.apple.sleep.sleep-mode"}}]}]}
    """.utf8)
    #expect(FocusReader.parse(assertionsData: missingConfig, modeConfigurationsData: nil)
        == FocusInfo(modeIdentifier: "com.apple.sleep.sleep-mode", name: nil, symbol: nil))
}

@Test func m10FocusReaderReadsFilesAndFailsSafeWhenMissing() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "rebar-focus-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let assertionsURL = directory.appending(path: "Assertions.json")
    let modesURL = directory.appending(path: "ModeConfigurations.json")
    #expect(FocusReader.read(assertionsURL: assertionsURL, modeConfigurationsURL: modesURL) == nil)

    try "{\"data\":[{\"storeAssertionRecords\":[{\"assertionDetails\":{\"assertionDetailsModeIdentifier\":\"com.apple.donotdisturb.mode.default\"}}]}]}"
        .write(to: assertionsURL, atomically: true, encoding: .utf8)
    let info = FocusReader.read(assertionsURL: assertionsURL, modeConfigurationsURL: modesURL)
    #expect(info?.modeIdentifier == "com.apple.donotdisturb.mode.default")
    #expect(info?.symbol == nil)
}
