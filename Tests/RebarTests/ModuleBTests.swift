import Foundation
import Testing
@testable import Rebar

private let moduleBDisplay = DisplayInfo(uuid: "TEST-DISPLAY", name: "Test", isMain: true)

@MainActor
private func moduleBContext(
    config: Config = Config(),
    state: BarState = BarState(),
    now: Date = Date(timeIntervalSince1970: 1_780_000_000),
    appearance: ColorAppearance = .dark
) -> ModuleContext {
    ModuleContext(
        config: config,
        resolved: config.resolve(),
        state: state,
        now: now,
        appearance: appearance,
        display: moduleBDisplay
    )
}

private func moduleBText(_ element: RenderElement?) -> (text: String, color: ColorPair)? {
    guard let element, case .text(let string, _, let color) = element.content else {
        return nil
    }
    return (string, color)
}

private func moduleBSymbol(_ element: RenderElement?) -> (name: String, color: ColorPair)? {
    guard let element, case .symbol(let name, _, let color) = element.content else {
        return nil
    }
    return (name, color)
}

private func moduleBBattery(_ element: RenderElement?) -> (level: Double, charging: Bool, fill: ColorPair)? {
    guard let element, case .battery(let level, let charging, _, _, let fill) = element.content else { return nil }
    return (level, charging, fill)
}

private func moduleBGlyph(_ element: RenderElement?) -> (glyph: String, color: ColorPair)? {
    guard let element, case .glyph(let glyph, _, let color) = element.content else {
        return nil
    }
    return (glyph, color)
}

// MARK: - Now playing

@Test @MainActor
func nowPlayingFormatsArtistAndTitle() {
    var state = BarState()
    state.nowPlaying = NowPlayingInfo(
        source: "spotify",
        artist: "  Artist ",
        title: " Title  ",
        isPlaying: true
    )
    let ctx = moduleBContext(state: state)
    let elements = NowPlayingModule.render(ctx)
    #expect(elements.count == 2)

    let icon = moduleBSymbol(elements.first)
    #expect(icon?.name == "music.note")
    #expect(icon?.color == ctx.tokens.textMuted)

    let text = moduleBText(elements.last)
    #expect(text?.text == "Artist – Title")
    #expect(text?.color == ctx.tokens.textMuted)

    var config = Config()
    config.modules.nowPlaying.format = "{title} by {artist}"
    let custom = moduleBContext(config: config, state: state)
    #expect(moduleBText(NowPlayingModule.render(custom).last)?.text == "Title by Artist")
}

@Test @MainActor
func nowPlayingHidesWhenPaused() {
    var state = BarState()
    state.nowPlaying = NowPlayingInfo(source: "music", artist: "A", title: "T", isPlaying: false)
    #expect(NowPlayingModule.render(moduleBContext(state: state)).isEmpty)

    var config = Config()
    config.modules.nowPlaying.hideWhenPaused = false
    let ctx = moduleBContext(config: config, state: state)
    let elements = NowPlayingModule.render(ctx)
    #expect(elements.count == 2)
    let text = moduleBText(elements.last)
    #expect(text?.text == "A – T")
    #expect(text?.color == ctx.tokens.textFaint) // paused steps down one tone
    #expect(moduleBSymbol(elements.first)?.color == ctx.tokens.textFaint)
}

@Test @MainActor
func nowPlayingFiltersSources() {
    var state = BarState()
    state.nowPlaying = NowPlayingInfo(source: "music", artist: "A", title: "T", isPlaying: true)

    var config = Config()
    config.modules.nowPlaying.sources = ["spotify"]
    #expect(NowPlayingModule.render(moduleBContext(config: config, state: state)).isEmpty)

    config.modules.nowPlaying.sources = ["music"]
    #expect(NowPlayingModule.render(moduleBContext(config: config, state: state)).count == 2)

    // No now-playing state hides the module.
    #expect(NowPlayingModule.render(moduleBContext(config: config)).isEmpty)
}

@Test @MainActor
func nowPlayingCleansMissingArtist() {
    var state = BarState()
    state.nowPlaying = NowPlayingInfo(source: "spotify", artist: "   ", title: "  Title  ", isPlaying: true)
    #expect(moduleBText(NowPlayingModule.render(moduleBContext(state: state)).last)?.text == "Title")

    state.nowPlaying = NowPlayingInfo(source: "spotify", artist: nil, title: "Title", isPlaying: true)
    #expect(moduleBText(NowPlayingModule.render(moduleBContext(state: state)).last)?.text == "Title")

    state.nowPlaying = NowPlayingInfo(source: "spotify", artist: "Artist", title: "  ", isPlaying: true)
    #expect(moduleBText(NowPlayingModule.render(moduleBContext(state: state)).last)?.text == "Artist")

    state.nowPlaying = NowPlayingInfo(source: "spotify", artist: " ", title: nil, isPlaying: true)
    #expect(NowPlayingModule.render(moduleBContext(state: state)).isEmpty)
}

@Test @MainActor
func nowPlayingTruncatesToMaxChars() {
    var state = BarState()
    state.nowPlaying = NowPlayingInfo(source: "spotify", artist: "ABCDEF", title: "GHIJKLMN", isPlaying: true)
    var config = Config()
    config.modules.nowPlaying.maxChars = 8
    let ctx = moduleBContext(config: config, state: state)
    let text = moduleBText(NowPlayingModule.render(ctx).last)?.text
    #expect(text == "ABCDEF …")
    #expect(text?.count == 8)
}

// MARK: - Clock

@Test @MainActor
func clockFormatsFixedDateAndIcon() throws {
    let calendar = Calendar.current
    var components = DateComponents()
    components.year = 2026
    components.month = 3
    components.day = 5
    components.hour = 9
    components.minute = 7
    components.second = 0
    let date = try #require(calendar.date(from: components))

    var config = Config()
    config.modules.clock.format = "%Y-%m-%d %H:%M"
    let dated = ClockModule.render(moduleBContext(config: config, now: date))
    #expect(dated.count == 2)
    #expect(moduleBText(dated.first)?.text == "Thu 05")
    config.modules.clock.date = ""
    let ctx = moduleBContext(config: config, now: date)
    let elements = ClockModule.render(ctx)
    #expect(elements.count == 1)
    let text = moduleBText(elements.last)
    #expect(text?.text == "2026-03-05 09:07")
    #expect(text?.color == ctx.tokens.text)

    config.modules.clock.format = "%H:%M:%S"
    let seconds = moduleBContext(config: config, now: date)
    #expect(moduleBText(ClockModule.render(seconds).last)?.text == "09:07:00")
}

// MARK: - CPU / RAM

@Test @MainActor
func cpuAndRamFormatRoundedValues() {
    var state = BarState()
    state.cpuPercent = 12.6
    state.ramPercent = 73.4
    var config = Config()
    config.modules.cpu.format = "C {value}%"
    config.modules.ram.format = "R {value}%"
    let ctx = moduleBContext(config: config, state: state)

    let cpu = CpuModule.render(ctx)
    #expect(cpu.map { moduleBText($0)?.text } == ["C", "13%"])
    #expect(moduleBText(cpu.first)?.color == ctx.tokens.textFaint)
    #expect(moduleBText(cpu.last)?.color == ctx.tokens.text)

    let ram = RamModule.render(ctx)
    #expect(ram.map { moduleBText($0)?.text } == ["R", "73%"])
    #expect(moduleBText(ram.first)?.color == ctx.tokens.textFaint)
    #expect(moduleBText(ram.last)?.color == ctx.tokens.text)

    var withIcons = config
    withIcons.modules.cpu.common.icon = "cpu"
    withIcons.modules.ram.common.icon = "memorychip"
    let iconCtx = moduleBContext(config: withIcons, state: state)
    let cpuWithIcon = CpuModule.render(iconCtx)
    #expect(cpuWithIcon.count == 3)
    #expect(moduleBSymbol(cpuWithIcon.first)?.name == "cpu")
    #expect(moduleBText(cpuWithIcon.last)?.text == "13%")
    let ramWithIcon = RamModule.render(iconCtx)
    #expect(ramWithIcon.count == 3)
    #expect(moduleBSymbol(ramWithIcon.first)?.name == "memorychip")
    #expect(moduleBText(ramWithIcon.last)?.text == "73%")
}

@Test @MainActor
func cpuAndRamHideWhenValueMissing() {
    let ctx = moduleBContext()
    #expect(CpuModule.render(ctx).isEmpty)
    #expect(RamModule.render(ctx).isEmpty)
}

// MARK: - Battery

@Test @MainActor
func batteryWarnsBelowThresholdAndHiddenWhenAbsent() {
    var state = BarState()
    state.battery = BatteryInfo(percent: 15.4, isPresent: true, isCharging: false)
    let lowCtx = moduleBContext(state: state)
    let low = BatteryModule.render(lowCtx)
    #expect(low.count == 2)
    #expect(moduleBBattery(low.first)?.level == 0.154)
    #expect(moduleBBattery(low.first)?.fill == lowCtx.tokens.warning)
    #expect(moduleBText(low.last)?.text == "15%")
    #expect(moduleBText(low.last)?.color == lowCtx.tokens.warning)

    // Charging suppresses the warning color.
    state.battery = BatteryInfo(percent: 15, isPresent: true, isCharging: true)
    let chargingCtx = moduleBContext(state: state)
    #expect(moduleBBattery(BatteryModule.render(chargingCtx).first)?.charging == true)
    #expect(moduleBBattery(BatteryModule.render(chargingCtx).first)?.fill == chargingCtx.tokens.success)
    #expect(moduleBText(BatteryModule.render(chargingCtx).last)?.color == chargingCtx.tokens.text)

    // At the threshold is not below it.
    state.battery = BatteryInfo(percent: 20, isPresent: true, isCharging: false)
    let okCtx = moduleBContext(state: state)
    #expect(moduleBText(BatteryModule.render(okCtx).last)?.color == okCtx.tokens.text)

    // Custom format and icon override.
    var config = Config()
    config.modules.battery.format = "B{percent}"
    config.modules.battery.common.icon = "battery.75"
    let customCtx = moduleBContext(config: config, state: state)
    let custom = BatteryModule.render(customCtx)
    #expect(custom.count == 2)
    #expect(moduleBSymbol(custom.first)?.name == "battery.75")
    #expect(moduleBText(custom.last)?.text == "B20")

    // A Mac without a battery hides the module.
    state.battery = BatteryInfo(percent: 80, isPresent: false, isCharging: false)
    #expect(BatteryModule.render(moduleBContext(state: state)).isEmpty)
    state.battery = nil
    #expect(BatteryModule.render(moduleBContext(state: state)).isEmpty)
}

// MARK: - Wi-Fi

@Test @MainActor
func wifiOnlineOfflineSymbols() {
    var state = BarState()
    state.network = NetworkInfo(isConnected: true, rssi: -50)
    let onlineCtx = moduleBContext(state: state)
    let online = WifiModule.render(onlineCtx)
    #expect(online.count == 1)
    let onlineIcon = moduleBSymbol(online.first)
    #expect(onlineIcon?.name == "wifi")
    #expect(onlineIcon?.color == onlineCtx.tokens.textMuted)

    state.network = NetworkInfo(isConnected: false, rssi: nil)
    let offlineCtx = moduleBContext(state: state)
    let offline = WifiModule.render(offlineCtx)
    #expect(offline.count == 1)
    let offlineIcon = moduleBSymbol(offline.first)
    #expect(offlineIcon?.name == "wifi.slash")
    #expect(offlineIcon?.color == offlineCtx.tokens.warning)
}

@Test @MainActor
func wifiShowsLabelInIconLabelMode() {
    var config = Config()
    config.modules.wifi.show = .iconLabel
    var state = BarState()
    state.network = NetworkInfo(isConnected: true, rssi: -55)
    let onlineCtx = moduleBContext(config: config, state: state)
    let online = WifiModule.render(onlineCtx)
    #expect(online.count == 2)
    #expect(moduleBSymbol(online.first)?.name == "wifi")
    let onlineLabel = moduleBText(online.last)
    #expect(onlineLabel?.text == "online")
    #expect(onlineLabel?.color == onlineCtx.tokens.textMuted)

    state.network = NetworkInfo(isConnected: false, rssi: nil)
    let offlineCtx = moduleBContext(config: config, state: state)
    let offline = WifiModule.render(offlineCtx)
    #expect(offline.count == 2)
    let offlineIcon = moduleBSymbol(offline.first)
    #expect(offlineIcon?.name == "wifi.slash")
    #expect(offlineIcon?.color == offlineCtx.tokens.warning)
    let offlineLabel = moduleBText(offline.last)
    #expect(offlineLabel?.text == "offline")
    #expect(offlineLabel?.color == offlineCtx.tokens.warning)
}

@Test @MainActor
func wifiUsesGlyphAndCustomIcon() {
    var config = Config()
    config.modules.wifi.common.iconGlyph = "W"
    var state = BarState()
    state.network = NetworkInfo(isConnected: false, rssi: nil)
    let offlineCtx = moduleBContext(config: config, state: state)
    let offline = WifiModule.render(offlineCtx)
    #expect(offline.count == 1)
    let glyph = moduleBGlyph(offline.first)
    #expect(glyph?.glyph == "W")
    #expect(glyph?.color == offlineCtx.tokens.warning)

    state.network = NetworkInfo(isConnected: true, rssi: -40)
    let onlineCtx = moduleBContext(config: config, state: state)
    #expect(moduleBGlyph(WifiModule.render(onlineCtx).first)?.color == onlineCtx.tokens.textMuted)

    config.modules.wifi.common.iconGlyph = nil
    config.modules.wifi.common.icon = "antenna.radiowaves.left.and.right"
    config.modules.wifi.common.fontWeight = .bold
    let customCtx = moduleBContext(config: config, state: state)
    let custom = WifiModule.render(customCtx)
    #expect(moduleBSymbol(custom.first)?.name == "antenna.radiowaves.left.and.right")
    #expect(custom.first?.weight == .bold)
}

@Test @MainActor
func wifiRendersThroughModuleEngineWithDefaultConfig() {
    var state = BarState()
    state.network = NetworkInfo(isConnected: true, rssi: -50)
    let ctx = moduleBContext(state: state)
    let elements = ModuleEngine.render(name: "wifi", context: ctx)
    #expect(elements.count == 1)
    let symbol = moduleBSymbol(elements.first)
    #expect(symbol?.name == "wifi")
    #expect(symbol?.color == ctx.tokens.textMuted)
}

// MARK: - Common behavior

@Test @MainActor
func modulesRespectHiddenFlag() {
    var config = Config()
    config.modules.nowPlaying.common.hidden = true
    config.modules.clock.common.hidden = true
    config.modules.cpu.common.hidden = true
    config.modules.ram.common.hidden = true
    config.modules.battery.common.hidden = true
    config.modules.wifi.common.hidden = true

    var state = BarState()
    state.nowPlaying = NowPlayingInfo(source: "spotify", artist: "A", title: "T", isPlaying: true)
    state.cpuPercent = 10
    state.ramPercent = 50
    state.battery = BatteryInfo(percent: 80, isPresent: true, isCharging: false)
    state.network = NetworkInfo(isConnected: true, rssi: nil)

    let ctx = moduleBContext(config: config, state: state)
    #expect(NowPlayingModule.render(ctx).isEmpty)
    #expect(ClockModule.render(ctx).isEmpty)
    #expect(CpuModule.render(ctx).isEmpty)
    #expect(RamModule.render(ctx).isEmpty)
    #expect(BatteryModule.render(ctx).isEmpty)
    #expect(WifiModule.render(ctx).isEmpty)
}

@Test @MainActor
func modulesWrapWhenBackgroundConfigured() {
    let background = ColorPair(both: RGBA(r: 0.1, g: 0.1, b: 0.1))
    var config = Config()
    config.modules.clock.common.background = background
    config.modules.clock.common.paddingX = 4
    let ctx = moduleBContext(config: config)
    let elements = ClockModule.render(ctx)
    #expect(elements.count == 1)
    guard let first = elements.first, case .chip(let children, let bg, let radius, let paddingX) = first.content else {
        Issue.record("expected a wrapped chip")
        return
    }
    #expect(children.count == 2) // muted date, time
    #expect(bg == background)
    #expect(radius == ctx.resolved.pill.radius)
    #expect(paddingX == 4)
}
