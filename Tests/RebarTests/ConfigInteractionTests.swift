import Foundation
import Testing
@testable import Rebar

private func configDecodeFailure(_ source: String, path: String? = nil) -> ConfigError? {
    do {
        _ = try ConfigLoader.decode(source, path: path)
        return nil
    } catch {
        return error
    }
}

@Test func configLoaderHandlesFrontAppIconKinds() throws {
    let toggle = try ConfigLoader.decode("version = 1\n[modules.front_app]\nicon = false\nmax_chars = 12\n")
    #expect(toggle.modules.frontApp.icon == false)
    #expect(toggle.modules.frontApp.maxChars == 12)
    #expect(toggle.modules.frontApp.common.icon == nil)
    let symbol = try ConfigLoader.decode("version = 1\n[modules.front_app]\nicon = \"app.fill\"\n")
    #expect(symbol.modules.frontApp.icon)
    #expect(symbol.modules.frontApp.common.icon == "app.fill")
    let bad = try #require(configDecodeFailure("version = 1\n[modules.front_app]\nicon = 3\n"))
    #expect(bad.kind == .validation)
    #expect(bad.line == 3)
}

@Test func configLoaderDecodesOnClickAndSettingsModule() throws {
    let config = try ConfigLoader.decode("""
    version = 1
    [layout]
    left = ["workspaces"]
    center = []
    right = ["wifi", "settings"]
    [modules.wifi]
    on_click = "none"
    [modules.clock]
    on_click = "open /Applications/Safari.app"
    [modules.cpu]
    on_click = "open com.apple.ActivityMonitor"
    [modules.ram]
    on_click = "open https://example.com/status"
    [modules.battery]
    on_click = "default"
    [modules.settings]
    icon = "gearshape"
    on_click = "default"
    """)
    #expect(config.modules.wifi.common.onClick == .some(.none))
    #expect(config.modules.clock.common.onClick == .open("/Applications/Safari.app"))
    #expect(config.modules.cpu.common.onClick == .open("com.apple.ActivityMonitor"))
    #expect(config.modules.ram.common.onClick == .open("https://example.com/status"))
    #expect(config.modules.battery.common.onClick == .defaultAction)
    #expect(config.modules.settings.common.icon == "gearshape")
    #expect(config.modules.settings.common.onClick == .defaultAction)
    #expect(config.layout.right == [.module("wifi"), .module("settings")])

    let roundTrip = try ConfigLoader.decode(ConfigSerializer.toTOML(config))
    #expect(roundTrip == config)
    #expect(ConfigSerializer.toTOML(roundTrip) == ConfigSerializer.toTOML(config))
}

@Test func configLoaderValidatesOnClickValues() throws {
    let valid = try ConfigLoader.decode("""
    version = 1
    [modules.clock]
    on_click = "open   ~/notes.txt"
    """)
    #expect(valid.modules.clock.common.onClick == .open("~/notes.txt"))
    #expect(OnClickAction(rawValue: "default") == .defaultAction)
    #expect(OnClickAction(rawValue: "none") == OnClickAction.none)
    #expect(OnClickAction(rawValue: "open /tmp/x") == .open("/tmp/x"))
    #expect(OnClickAction(rawValue: "open") == nil)
    #expect(OnClickAction(rawValue: "open   ") == nil)
    #expect(OnClickAction(rawValue: "launch Safari") == nil)
    #expect(OnClickAction(rawValue: "") == nil)

    for bad in [
        "version = 1\n[modules.clock]\non_click = \"launch Safari\"\n",
        "version = 1\n[modules.clock]\non_click = \"open\"\n",
        "version = 1\n[modules.clock]\non_click = \"open   \"\n",
        "version = 1\n[modules.clock]\non_click = true\n",
        "version = 1\n[modules.wifi]\non_click = 3\n",
    ] {
        let error = try #require(configDecodeFailure(bad), "\(bad)")
        #expect(error.kind == .validation)
        #expect(error.line == 3)
        #expect(error.column != nil)
        #expect(error.message.contains("on_click"))
    }
}

@Test func configLoaderAcceptsSettingsInLayoutAndRejectsUnknownModule() throws {
    let ok = try ConfigLoader.decode("version = 1\n[layout]\nright = [\"settings\"]\n")
    #expect(ok.layout.right == [.module("settings")])
    let duplicate = try #require(configDecodeFailure("version = 1\n[layout]\nright = [\"settings\", \"settings\"]\n"))
    #expect(duplicate.kind == .validation)
    #expect(duplicate.message.contains("duplicate"))
    let unknown = try #require(configDecodeFailure("version = 1\n[layout]\nright = [\"bogus\"]\n"))
    #expect(unknown.kind == .validation)
    #expect(unknown.message.contains("bogus"))
}
