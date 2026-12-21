import Foundation
import Testing
@testable import Rebar

private func popupDecodeFailure(_ source: String) -> ConfigError? {
    do {
        _ = try ConfigLoader.decode(source)
        return nil
    } catch {
        return error
    }
}

@Test func configLoaderDecodesPopupKeysAndOnClick() throws {
    let config = try ConfigLoader.decode("""
    version = 1
    [modules.clock]
    first_weekday = "monday"
    [modules.battery]
    critical_threshold = 5
    on_click = "default"
    [modules.cpu]
    on_click = "open x-apple.systempreferences:com.apple.Activity-Settings.extension"
    [modules.ram]
    on_click = "none"
    """)
    #expect(config.modules.clock.firstWeekday == .monday)
    #expect(config.modules.battery.criticalThreshold == 5)
    #expect(config.modules.cpu.common.onClick == .open("x-apple.systempreferences:com.apple.Activity-Settings.extension"))
    #expect(config.modules.ram.common.onClick == Optional(ModuleClickAction.none))
    #expect(config.modules.battery.common.onClick == .default)

    let good = try ConfigLoader.decode("""
    version = 1
    [modules.clock]
    first_weekday = "sunday"
    [modules.battery]
    critical_threshold = 0
    on_click = "open /Applications/Safari.app"
    """)
    #expect(good.modules.clock.firstWeekday == .sunday)
    #expect(good.modules.battery.criticalThreshold == 0)
    #expect(good.modules.battery.common.onClick == .open("/Applications/Safari.app"))

    let serialized = ConfigSerializer.toTOML(config)
    #expect(serialized.contains("first_weekday = \"monday\""))
    #expect(serialized.contains("critical_threshold = 5.0"))
    #expect(serialized.contains("on_click = \"open x-apple.systempreferences:com.apple.Activity-Settings.extension\""))
    #expect(try ConfigLoader.decode(serialized) == config)
}

@Test func configLoaderRejectsInvalidPopupKeys() throws {
    let cases = [
        "version = 1\n[modules.battery]\ncritical_threshold = 101\n",
        "version = 1\n[modules.battery]\ncritical_threshold = -1\n",
        "version = 1\n[modules.battery]\ncritical_threshold = \"low\"\n",
        "version = 1\n[modules.clock]\nfirst_weekday = \"funday\"\n",
        "version = 1\n[modules.clock]\nfirst_weekday = 1\n",
        "version = 1\n[modules.clock]\non_click = 1\n",
        "version = 1\n[modules.clock]\non_click = \"bogus\"\n",
        "version = 1\n[modules.clock]\non_click = \"open \"\n",
        "version = 1\n[modules.clock]\non_click = \"open\"\n",
    ]
    for source in cases {
        let error = try #require(popupDecodeFailure(source), "\(source)")
        #expect(error.kind == .validation, "\(source)")
        #expect(error.line == 3, "\(source)")
        #expect(error.column != nil, "\(source)")
    }
    let day = try #require(popupDecodeFailure("version = 1\n[modules.clock]\nfirst_weekday = \"funday\"\n"))
    #expect(day.message.contains("first_weekday"))
    let click = try #require(popupDecodeFailure("version = 1\n[modules.clock]\non_click = \"bogus\"\n"))
    #expect(click.message.contains("on_click"))
}

@Test @MainActor
func batteryCriticalThresholdUsesDangerInModule() {
    var state = BarState()
    state.battery = BatteryInfo(percent: 9, isPresent: true, isCharging: false)
    let config = Config()
    let context = ModuleContext(
        config: config,
        resolved: config.resolve(),
        state: state,
        now: Date(timeIntervalSince1970: 1_780_000_000),
        appearance: .dark,
        display: DisplayInfo(uuid: "TEST", name: "Test", isMain: true)
    )
    let elements = BatteryModule.render(context)
    guard case .text(_, _, let color)? = elements.last?.content else {
        Issue.record("battery module did not render text")
        return
    }
    #expect(color == context.tokens.danger)
}
