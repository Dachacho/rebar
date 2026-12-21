import AppKit
import Foundation
import Testing
@testable import Rebar

// MARK: - Click resolution

@MainActor @Test func defaultClickActionsMatchSpec() {
    let config = Config()
    #expect(ClickActionResolver.action(for: "workspaces", config: config) == .switchWorkspace)
    #expect(ClickActionResolver.action(for: "wifi", config: config) == .open(ClickActionResolver.wifiSettingsTarget))
    #expect(ClickActionResolver.action(for: "focus", config: config) == .open(ClickActionResolver.focusSettingsTarget))
    #expect(ClickActionResolver.action(for: "keyboard", config: config) == .open(ClickActionResolver.keyboardSettingsTarget))
    #expect(ClickActionResolver.action(for: "front_app", config: config) == .none)
    #expect(ClickActionResolver.action(for: "now_playing", config: config) == .none)
    #expect(ClickActionResolver.action(for: "separator", config: config) == .none)
    #expect(ClickActionResolver.action(for: "spacer", config: config) == .none)
    #expect(ClickActionResolver.action(for: "clock", config: config) == .popup)
    #expect(ClickActionResolver.action(for: "cpu", config: config) == .popup)
    #expect(ClickActionResolver.action(for: "ram", config: config) == .popup)
    #expect(ClickActionResolver.action(for: "battery", config: config) == .popup)
    #expect(ClickActionResolver.action(for: "settings", config: config) == .openSettingsWindow)
    #expect(ClickActionResolver.workspaceChipAction(config: config) == .switchWorkspace)
}

@MainActor @Test func onClickOverridesModuleAction() {
    var config = Config()
    config.modules.clock.common.onClick = .some(OnClickAction.none)
    config.modules.cpu.common.onClick = .some(.open("/tmp/report.txt"))
    config.modules.ram.common.onClick = .some(.defaultAction)
    config.modules.workspaces.common.onClick = .some(.open("com.apple.Safari"))
    #expect(ClickActionResolver.action(for: "clock", config: config) == ClickAction.none)
    #expect(ClickActionResolver.action(for: "cpu", config: config) == ClickAction.open("/tmp/report.txt"))
    #expect(ClickActionResolver.action(for: "ram", config: config) == ClickAction.popup)
    #expect(ClickActionResolver.workspaceChipAction(config: config) == ClickAction.open("com.apple.Safari"))

    config.modules.workspaces.common.onClick = nil
    config.modules.workspaces.click = .none
    #expect(ClickActionResolver.action(for: "workspaces", config: config) == ClickAction.none)
    #expect(ClickActionResolver.workspaceChipAction(config: config) == ClickAction.none)

    config.modules.frontApp.common.onClick = .some(.defaultAction)
    #expect(ClickActionResolver.action(for: "front_app", config: config) == ClickAction.none)
    config.modules.frontApp.common.onClick = .some(.open("https://example.com"))
    #expect(ClickActionResolver.action(for: "front_app", config: config) == ClickAction.open("https://example.com"))
}

@Test func openTargetClassification() {
    #expect(OpenTarget.classify("https://example.com") == .url("https://example.com"))
    #expect(OpenTarget.classify("x-apple.systempreferences:com.apple.wifi-settings-extension")
        == .url("x-apple.systempreferences:com.apple.wifi-settings-extension"))
    #expect(OpenTarget.classify("/Applications/Safari.app") == .file("/Applications/Safari.app"))
    #expect(OpenTarget.classify("~/notes.txt")?.hasTildeExpandedPath == true)
    #expect(OpenTarget.classify("com.apple.Safari") == .bundleID("com.apple.Safari"))
    #expect(OpenTarget.classify("   ") == nil)
    #expect(OpenTarget.classify("") == nil)
}

private extension OpenTargetKind {
    var hasTildeExpandedPath: Bool {
        if case .file(let path) = self { return path.hasPrefix("/") && !path.hasPrefix("~") && path.hasSuffix("notes.txt") }
        return false
    }
}

// MARK: - Scroll stepping

@Test func scrollStepperStepsPerFortyPointsAndRateLimits() {
    var stepper = ScrollStepper()
    #expect(stepper.add(deltaY: -20, isInverted: false, timestamp: 0) == nil)
    #expect(stepper.add(deltaY: -19.9, isInverted: false, timestamp: 0.05) == nil)
    #expect(stepper.add(deltaY: -0.2, isInverted: false, timestamp: 0.06) == .next)
    // One step per 120 ms even with another full threshold immediately.
    #expect(stepper.add(deltaY: -40, isInverted: false, timestamp: 0.07) == nil)
    #expect(stepper.add(deltaY: -1, isInverted: false, timestamp: 0.17) == nil)
    #expect(stepper.add(deltaY: -1, isInverted: false, timestamp: 0.18) == .next)

    var upward = ScrollStepper()
    #expect(upward.add(deltaY: 40, isInverted: false, timestamp: 1.0) == .prev)
}

@Test func scrollStepperNormalizesNaturalScrolling() {
    var natural = ScrollStepper()
    // Natural scrolling inverts the event delta from the physical gesture.
    #expect(natural.add(deltaY: 40, isInverted: true, timestamp: 0) == .next)
    var standard = ScrollStepper()
    #expect(standard.add(deltaY: 40, isInverted: false, timestamp: 0) == .prev)
}

// MARK: - Settings module

private let settingsDisplay = DisplayInfo(uuid: "SETTINGS-D", name: "Test", isMain: true)

@MainActor
private func settingsContext(config: Config = Config(), hovered: Set<String> = []) -> ModuleContext {
    ModuleContext(
        config: config,
        resolved: config.resolve(),
        state: BarState(),
        now: Date(timeIntervalSince1970: 1_780_000_000),
        appearance: .dark,
        display: settingsDisplay,
        hoveredModules: hovered
    )
}

@Test @MainActor
func settingsModuleRendersFaintSymbolAndBrightensOnHover() throws {
    let ctx = settingsContext()
    let elements = SettingsModule.render(ctx)
    let symbol = try #require(elements.first)
    guard case .symbol(let name, let size, let color) = symbol.content else {
        Issue.record("expected symbol")
        return
    }
    #expect(name == "slider.horizontal.3")
    #expect(size == Config().bar.iconSize)
    #expect(color == ctx.tokens.textFaint)
    #expect(elements.count == 1)

    let hovered = SettingsModule.render(settingsContext(hovered: ["settings"]))
    let hoverSymbol = try #require(hovered.first)
    guard case .symbol(_, _, let hoverColor) = hoverSymbol.content else {
        Issue.record("expected symbol")
        return
    }
    #expect(hoverColor == ctx.tokens.text)
    #expect(ModuleEngine.render(name: "settings", context: ctx).count == 1)

    var config = Config()
    config.modules.settings.common.icon = "gearshape"
    let custom = SettingsModule.render(settingsContext(config: config))
    guard case .symbol(let customName, _, _) = try #require(custom.first).content else {
        Issue.record("expected symbol")
        return
    }
    #expect(customName == "gearshape")

    config.modules.settings.common.hidden = true
    #expect(SettingsModule.render(settingsContext(config: config)).isEmpty)
}

// MARK: - Right-click menu

@Test @MainActor
func contextMenuItemsAndPrivacyCheckbox() throws {
    let items = ContextMenuModel.items(privacyEnabled: false)
    #expect(items == [.settings, .privacy(enabled: false), .separator, .reloadConfig, .openConfigFile, .quit])
    #expect(items.map(\.title) == ["Settings…", "Privacy mode", "", "Reload config", "Open config file", "Quit rebar"])

    let target = BarMenuTarget()
    let menu = ContextMenu.make(privacyEnabled: true, target: target)
    #expect(menu.items.count == 6)
    #expect(menu.items[0].title == "Settings…")
    #expect(menu.items[1].title == "Privacy mode")
    #expect(menu.items[1].state == .on)
    #expect(menu.items[2].isSeparatorItem)
    #expect(menu.items[3].title == "Reload config")
    #expect(menu.items[4].title == "Open config file")
    #expect(menu.items[5].title == "Quit rebar")
    let unchecked = ContextMenu.make(privacyEnabled: false, target: target)
    #expect(unchecked.items[1].state == .off)
}

// MARK: - Menu reveal detection

@Suite struct MenuBarDetectorTests {
    private let ownPID: Int32 = 900
    private let display = DisplayFootprint(id: "D", bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080))

    private func shown(_ windows: [WindowFootprint], displays: [DisplayFootprint]? = nil) -> Set<String> {
        MenuBarDetector.shownDisplays(displays: displays ?? [display], windows: windows, ownPID: ownPID)
    }

    @Test func topLayerWindowSpanningDisplayIsMenuBar() {
        let menu = WindowFootprint(
            ownerPID: 200, layer: 24,
            bounds: CGRect(x: 0, y: 0, width: 1920, height: 24)
        )
        #expect(shown([menu]) == ["D"])
    }

    @Test func normalWindowsAndLowLayersAreIgnored() {
        let normal = WindowFootprint(
            ownerPID: 200, layer: 0,
            bounds: CGRect(x: 0, y: 0, width: 1920, height: 24)
        )
        let overlay = WindowFootprint(
            ownerPID: 200, layer: 5,
            bounds: CGRect(x: 0, y: 0, width: 1920, height: 24)
        )
        #expect(shown([normal, overlay]).isEmpty)
    }

    @Test func partialWidthHeightOffTopAndTransparentWindowsIgnored() {
        let narrow = WindowFootprint(ownerPID: 200, layer: 24, bounds: CGRect(x: 0, y: 0, width: 400, height: 24))
        let tall = WindowFootprint(ownerPID: 200, layer: 24, bounds: CGRect(x: 0, y: 0, width: 1920, height: 80))
        let shifted = WindowFootprint(ownerPID: 200, layer: 24, bounds: CGRect(x: 0, y: 60, width: 1920, height: 24))
        let transparent = WindowFootprint(ownerPID: 200, layer: 24, bounds: CGRect(x: 0, y: 0, width: 1920, height: 24), alpha: 0)
        let own = WindowFootprint(ownerPID: ownPID, layer: 24, bounds: CGRect(x: 0, y: 0, width: 1920, height: 24))
        #expect(shown([narrow, tall, shifted, transparent, own]).isEmpty)
    }

    @Test func menuBarOnOtherDisplayDoesNotFadeThisOne() {
        let other = DisplayFootprint(id: "E", bounds: CGRect(x: 1920, y: 0, width: 2560, height: 1440))
        let menu = WindowFootprint(
            ownerPID: 200, layer: 24,
            bounds: CGRect(x: 1920, y: 0, width: 2560, height: 24)
        )
        #expect(shown([menu], displays: [display, other]) == ["E"])
    }
}
