import Foundation
import Testing
@testable import Rebar

private let privacyDisplay = DisplayInfo(uuid: "D1", name: "Built-in", isMain: true, isBuiltin: true)
private let privacyDate = Date(timeIntervalSince1970: 1_700_000_000)

@MainActor
private func privacyContext(
    config: Config = Config(),
    state: BarState = BarState()
) -> ModuleContext {
    ModuleContext(
        config: config,
        resolved: config.resolve(),
        state: state,
        now: privacyDate,
        appearance: .dark,
        display: privacyDisplay
    )
}

@MainActor
private func privacyChipChildren(_ elements: [RenderElement]) -> [[RenderElement]] {
    elements.compactMap { element in
        if case .chip(let children, _, _, _) = element.content { return children }
        return nil
    }
}

private func containsAppIcon(_ elements: [RenderElement]) -> Bool {
    if elements.contains(where: { if case .appIcon = $0.content { return true }; return false }) { return true }
    return elements.contains { element in
        if case .chip(let children, _, _, _) = element.content { return containsAppIcon(children) }
        return false
    }
}

@Test @MainActor func privacyHidesNowPlaying() {
    var state = BarState()
    state.nowPlaying = NowPlayingInfo(source: "spotify", artist: "Artist", title: "Title", isPlaying: true)
    #expect(!NowPlayingModule.render(privacyContext(state: state)).isEmpty)

    state.privacyMode = true
    #expect(NowPlayingModule.render(privacyContext(state: state)).isEmpty)
}

@Test @MainActor func privacyHidesFrontAppNameButKeepsIcon() throws {
    var state = BarState()
    state.frontApp = FrontAppInfo(name: "Safari", bundleID: "com.apple.Safari", pid: 42)
    state.privacyMode = true

    var config = Config()
    config.modules.frontApp.icon = true
    let withIcon = FrontAppModule.render(privacyContext(config: config, state: state))
    #expect(withIcon == [RenderElement(.appIcon(pid: 42, size: 16))])

    // With no icon configured there is nothing left to show.
    config.modules.frontApp.icon = false
    #expect(FrontAppModule.render(privacyContext(config: config, state: state)).isEmpty)

    // Turning privacy off brings the name back.
    state.privacyMode = false
    let normal = FrontAppModule.render(privacyContext(config: config, state: state))
    try #require(normal.count == 1)
    guard case .text(let name, _, _) = normal[0].content else {
        Issue.record("expected front app name")
        return
    }
    #expect(name == "Safari")
}

@Test @MainActor func privacyHidesWorkspaceAppIconsOnly() throws {
    var config = Config()
    config.modules.workspaces.appIcons = .all
    config.modules.workspaces.maxIcons = 3
    var state = BarState()
    state.workspace = WorkspaceSnapshot(
        available: true,
        paused: false,
        occupied: [WorkspaceEntry(id: "1", apps: [
            WorkspaceApp(pid: 10, launchedAt: nil),
            WorkspaceApp(pid: 11, launchedAt: nil),
        ])],
        displays: [DisplayWorkspaceStatus(displayUUID: "D1", activeWorkspace: "1")]
    )

    let normal = WorkspacesModule.render(privacyContext(config: config, state: state))
    let normalChips = privacyChipChildren(normal)
    try #require(normalChips.count == 1)
    #expect(containsAppIcon(normalChips[0]))
    #expect(normalChips[0].filter { if case .text = $0.content { return true }; return false }.count == 1)

    state.privacyMode = true
    let privateElements = WorkspacesModule.render(privacyContext(config: config, state: state))
    let privateChips = privacyChipChildren(privateElements)
    try #require(privateChips.count == 1)
    #expect(!containsAppIcon(privateElements))
    let labels = privateChips[0].compactMap { element -> String? in
        if case .text(let text, _, _) = element.content { return text }
        return nil
    }
    #expect(labels == ["1"])
}

@Test @MainActor func privacyHidesOnlyPrivateCustomModules() throws {
    var config = Config()
    config.modules.custom["secret"] = CustomModuleConfig(format: "{text}", isPrivate: true)
    config.modules.custom["public"] = CustomModuleConfig(format: "{text}", isPrivate: false)
    var state = BarState()
    state.customModules["secret"] = CustomModuleValue(text: "hidden value")
    state.customModules["public"] = CustomModuleValue(text: "visible value")

    let normal = privacyContext(config: config, state: state)
    #expect(!CustomModule.render(id: "secret", context: normal).isEmpty)
    #expect(!CustomModule.render(id: "public", context: normal).isEmpty)

    state.privacyMode = true
    let privateContext = privacyContext(config: config, state: state)
    #expect(CustomModule.render(id: "secret", context: privateContext).isEmpty)
    let publicElements = CustomModule.render(id: "public", context: privateContext)
    try #require(publicElements.count == 1)
    guard case .text(let text, _, _) = publicElements[0].content else {
        Issue.record("expected custom text")
        return
    }
    #expect(text == "visible value")
}

@Test @MainActor func sectionHidesPrivateCustomModuleInPrivacyMode() throws {
    var config = Config()
    config.layout = LayoutConfig(left: [.module("custom.secret"), .module("custom.public")], center: [], right: [])
    config.modules.custom["secret"] = CustomModuleConfig(isPrivate: true)
    config.modules.custom["public"] = CustomModuleConfig(isPrivate: false)
    var state = BarState()
    state.customModules["secret"] = CustomModuleValue(text: "a")
    state.customModules["public"] = CustomModuleValue(text: "b")
    state.privacyMode = true
    let sections = SectionBuilder.build(layout: config.layout, context: privacyContext(config: config, state: state))
    #expect(sections.left.map(\.key) == ["custom.public"])
    #expect(sections.right.map(\.key) == [SectionBuilder.privacyIndicatorKey])
}

@Test func privacyStateAppliesCommandsInOrder() {
    var state = PrivacyState()
    #expect(!state.isEnabled)
    var result = state.apply(.on)
    #expect(result)
    #expect(state.isEnabled)
    result = state.apply(.toggle)
    #expect(!result)
    result = state.apply(.toggle)
    #expect(result)
    result = state.apply(.status)
    #expect(result) // status reads without changing
    result = state.apply(.off)
    #expect(!result)
    #expect(!state.isEnabled)
    result = state.apply(.status)
    #expect(!result)
    #expect(ControlRequest.parse("privacy status") == .privacy(.status))
}

@Test func controlProtocolParsesPrivacyRequestsAndReplies() {
    #expect(ControlRequest.parse("privacy on") == .privacy(.on))
    #expect(ControlRequest.parse("  privacy   toggle\r\n") == .privacy(.toggle))
    #expect(ControlRequest.parse("privacy off") == .privacy(.off))
    #expect(ControlRequest.parse("privacy") == nil)
    #expect(ControlRequest.parse("privacy maybe") == nil)
    #expect(ControlRequest.parse("set foo text=bar") == nil)
    #expect(ControlRequest.parse("") == nil)
    #expect(ControlRequest.privacy(.on).wire == "privacy on")

    #expect(ControlReply.ok("on").wire == "ok\non\n")
    #expect(ControlReply.ok().wire == "ok\n\n")
    #expect(ControlReply.error("bad").wire == "error\nbad\n")
}

private final class PrivacyBox: @unchecked Sendable {
    private let lock = NSLock()
    private var state = PrivacyState()

    func apply(_ action: PrivacyAction) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return state.apply(action)
    }
}

@Test func controlSocketServerServesPrivacyRequests() async throws {
    // Unix socket paths are capped at 104 bytes, so use a short /tmp name.
    let socketURL = URL(fileURLWithPath: "/tmp/rebar-ctl-\(UUID().uuidString.prefix(8)).sock")
    let server = ControlSocketServer(socketPath: socketURL)
    let privacy = PrivacyBox()
    #expect(server.start { request in
        guard case .privacy(let action) = request else { return .error("unknown request") }
        return .ok(privacy.apply(action) ? "on" : "off")
    })
    defer { server.stop() }

    let attributes = try FileManager.default.attributesOfItem(atPath: socketURL.path)
    #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)

    let first = await Task.detached { ControlSocketClient.send(.privacy(.toggle), socketPath: socketURL) }.value
    #expect(try first.get().payload == "on")
    let second = await Task.detached { ControlSocketClient.send(.privacy(.on), socketPath: socketURL) }.value
    #expect(try second.get().payload == "on")
    let third = await Task.detached { ControlSocketClient.send(.privacy(.off), socketPath: socketURL) }.value
    #expect(try third.get().payload == "off")
    let bad = await Task.detached { ControlSocketClient.sendRaw("privacy sideways\n", socketPath: socketURL) }.value
    if case .failure(.server(let message)) = bad {
        #expect(message.contains("usage: privacy"))
    } else {
        Issue.record("expected server error, got \(bad)")
    }

    let missingURL = URL(fileURLWithPath: "/tmp/rebar-missing-\(UUID().uuidString.prefix(8)).sock")
    let missing = await Task.detached { ControlSocketClient.send(.privacy(.on), socketPath: missingURL) }.value
    if case .failure(.notRunning) = missing {
    } else {
        Issue.record("expected notRunning, got \(missing)")
    }
}
