import Foundation
import Testing
@testable import Rebar

// MARK: - Fixtures

private let nativeDisplay = DisplayInfo(uuid: "D1", name: "Built-in", isMain: true)

private func nativeData(_ text: String) -> Data { Data(text.utf8) }

private func nativeContext(config: Config = Config(), state: BarState = BarState()) -> ModuleContext {
    ModuleContext(
        config: config,
        resolved: config.resolve(),
        state: state,
        now: Date(timeIntervalSince1970: 1_780_000_000),
        appearance: .dark,
        display: nativeDisplay
    )
}

private func nativeTempDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "rebar-native-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

// MARK: - Parsing status

@Test func statusLastErrorParsesAndClears() {
    let debug = nativeData(#"{"displays":[{"id":"D1","workspace":1}],"tiles":[]}"#)
    let failed = SpacemanParser.snapshot(
        stateJSON: nil,
        debugJSON: debug,
        statusJSON: nativeData(#"{"mode":"automatic","last_error":"2 window operations failed"}"#)
    )
    #expect(failed.lastError == "2 window operations failed")
    #expect(!failed.paused)

    let cleared = SpacemanParser.snapshot(
        stateJSON: nil,
        debugJSON: debug,
        statusJSON: nativeData(#"{"mode":"automatic","last_error":null}"#)
    )
    #expect(cleared.lastError == nil)

    let blank = SpacemanParser.snapshot(
        stateJSON: nil,
        debugJSON: debug,
        statusJSON: nativeData(#"{"mode":"paused","last_error":"   "}"#)
    )
    #expect(blank.lastError == nil)
    #expect(blank.paused)

    let nonString = SpacemanParser.snapshot(
        stateJSON: nil,
        debugJSON: debug,
        statusJSON: nativeData(#"{"mode":"automatic","last_error":42}"#)
    )
    #expect(nonString.lastError == nil)
}

@Test func fastSnapshotPreservesErrorAndKeepsFloatingAppsOccupied() {
    let previous = WorkspaceSnapshot(
        available: true,
        displays: [DisplayWorkspaceStatus(displayUUID: "D1", activeWorkspace: "1")],
        lastError: "1 window operation failed"
    )
    let state = nativeData("""
    {
      "active": [["Main", 3]],
      "slots": [[], [], []],
      "floating": [[{"app": {"pid": 500, "launched_at": 5000}, "window_id": 9}, 2]]
    }
    """)
    let fast = SpacemanParser.fastSnapshot(stateJSON: state, previous: previous, displays: [nativeDisplay])
    #expect(fast?.lastError == "1 window operation failed")
    #expect(fast?.displays.first?.activeWorkspace == "3")
    #expect(fast?.occupied == [WorkspaceEntry(id: "2", apps: [WorkspaceApp(pid: 500, launchedAt: 5000)])])
}

// MARK: - Gaps settings sync

@Test func gapsReaderResolvesTopOuterAndDefault() throws {
    let explicit = SpacemanGapsReader.parse("""
    version = 1
    [settings.gaps]
    inner = 6
    outer = 8
    top = 32
    """)
    #expect(explicit == SpacemanGaps(inner: 6, outer: 8, top: 32))
    #expect(explicit?.resolvedTop == 32)
    #expect(SpacemanGapsReader.warning(gaps: explicit, barHeight: 28) == nil)

    let outerOnly = SpacemanGapsReader.parse("version = 1\n[settings.gaps]\nouter = 24\n")
    #expect(outerOnly?.resolvedTop == 24)
    #expect(SpacemanGapsReader.warning(gaps: outerOnly, barHeight: 28)?.key == "24/28")
    #expect(SpacemanGapsReader.warning(gaps: outerOnly, barHeight: 28)?.text == "spaceman gaps.top 24 < bar 28")

    let empty = SpacemanGapsReader.parse("version = 1\n")
    #expect(empty?.resolvedTop == 0)
    #expect(SpacemanGapsReader.warning(gaps: empty, barHeight: 28)?.text == "spaceman gaps.top 0 < bar 28")
    #expect(SpacemanGapsReader.parse("not toml [") == nil)
    #expect(SpacemanGapsReader.warning(gaps: nil, barHeight: 28) == nil)

    let dir = try nativeTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    #expect(SpacemanGapsReader.read(at: dir.appending(path: "missing.toml")) == nil)
    let url = dir.appending(path: "config.toml")
    let source = "version = 1\n[settings.gaps]\ntop = 32\n"
    try source.write(to: url, atomically: true, encoding: .utf8)
    #expect(SpacemanGapsReader.read(at: url)?.top == 32)
    #expect(try String(contentsOf: url, encoding: .utf8) == source) // read-only
}

@Test func doctorGapsCheckUsesResolvedOuterAndTop() throws {
    let dir = try nativeTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    try "version = 1\n[settings.gaps]\nouter = 24\n".write(to: url, atomically: true, encoding: .utf8)
    let low = DoctorCommand.checkGapsTop(config: Config(), configURL: url)
    #expect(low.status == .warn)
    #expect(low.detail.contains("24.00"))

    try "version = 1\n[settings.gaps]\nouter = 24\ntop = 32\n".write(to: url, atomically: true, encoding: .utf8)
    let ok = DoctorCommand.checkGapsTop(config: Config(), configURL: url)
    #expect(ok.status == .ok)
    #expect(ok.detail.contains("32 >= 28"))
}

@Test func providerReadsSpacemanGapsWithoutWriting() async throws {
    let dir = try nativeTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    let source = "version = 1\n[settings.gaps]\ntop = 32\n"
    try source.write(to: url, atomically: true, encoding: .utf8)
    let provider = SpacemanProvider(supportDirectory: dir)
    #expect(await provider.gaps()?.top == 32)
    #expect(try String(contentsOf: url, encoding: .utf8) == source)
}

// MARK: - Badge trackers

@Test func spacemanErrorTrackerShowsExpiresAndClearsOnce() {
    let start = Date(timeIntervalSince1970: 1_000)
    var tracker = SpacemanErrorTracker()
    #expect(tracker.update(raw: nil, now: start) == false)
    var changed = tracker.update(raw: "2 window operations failed", now: start)
    #expect(changed)
    #expect(tracker.message == "2 window operations failed")
    #expect(tracker.update(raw: "2 window operations failed", now: start.addingTimeInterval(10)) == false)
    #expect(tracker.expireIfDue(now: start.addingTimeInterval(29)) == false)
    changed = tracker.expireIfDue(now: start.addingTimeInterval(30))
    #expect(changed)
    #expect(tracker.message == nil)
    // Same error still reported by spaceman stays hidden until it clears or changes.
    #expect(tracker.update(raw: "2 window operations failed", now: start.addingTimeInterval(31)) == false)
    #expect(tracker.message == nil)
    #expect(tracker.expireIfDue(now: start.addingTimeInterval(100)) == false)

    // Spaceman clears it, then reports it again: it shows again with a fresh 30 s timer.
    _ = tracker.update(raw: nil, now: start.addingTimeInterval(110))
    changed = tracker.update(raw: "2 window operations failed", now: start.addingTimeInterval(120))
    #expect(changed)
    #expect(tracker.message == "2 window operations failed")
    #expect(tracker.expireIfDue(now: start.addingTimeInterval(149)) == false)
    changed = tracker.expireIfDue(now: start.addingTimeInterval(150))
    #expect(changed)

    // A new message resets the timer.
    _ = tracker.update(raw: "new error", now: start.addingTimeInterval(200))
    #expect(tracker.message == "new error")
    changed = tracker.expireIfDue(now: start.addingTimeInterval(230))
    #expect(changed)
}

@Test func gapWarningShowsOncePerConditionAndRearmsAfterFix() {
    let start = Date(timeIntervalSince1970: 2_000)
    var tracker = GapWarningTracker()
    let bad = SpacemanGaps(top: 0)
    let good = SpacemanGaps(top: 32)
    #expect(tracker.update(gaps: bad, barHeight: 28, spacemanAvailable: false, now: start) == false)
    var changed = tracker.update(gaps: bad, barHeight: 28, spacemanAvailable: true, now: start)
    #expect(changed)
    #expect(tracker.text == "spaceman gaps.top 0 < bar 28")
    #expect(tracker.update(gaps: bad, barHeight: 28, spacemanAvailable: true, now: start.addingTimeInterval(1)) == false)
    changed = tracker.expireIfDue(now: start.addingTimeInterval(30))
    #expect(changed)
    #expect(tracker.text == nil)
    #expect(tracker.update(gaps: bad, barHeight: 28, spacemanAvailable: true, now: start.addingTimeInterval(40)) == false)
    // Fixing the gap resets the one-shot state; breaking it again warns once more.
    _ = tracker.update(gaps: good, barHeight: 28, spacemanAvailable: true, now: start.addingTimeInterval(50))
    changed = tracker.update(gaps: bad, barHeight: 28, spacemanAvailable: true, now: start.addingTimeInterval(60))
    #expect(changed)
    #expect(tracker.text == "spaceman gaps.top 0 < bar 28")
}

// MARK: - Workspaces module rendering

@Test @MainActor
func pausedShowsFaintPauseAtEndAndErrorDotAfterLastChip() throws {
    var config = Config()
    config.modules.workspaces.appIcons = .none
    let state = BarState(
        workspace: WorkspaceSnapshot(
            available: true,
            paused: true,
            occupied: [WorkspaceEntry(id: "4", apps: [])],
            displays: [DisplayWorkspaceStatus(displayUUID: "D1", activeWorkspace: "4")],
            lastError: "2 window operations failed"
        )
    )
    let ctx = nativeContext(config: config, state: state)
    let elements = WorkspacesModule.render(ctx)
    try #require(elements.count == 3)
    let chip = RenderElement(.chip(
        [RenderElement(.text("4", font: ModuleSupport.style(common: config.modules.workspaces.common, ctx: ctx).font, color: ctx.tokens.textFaint))],
        background: nil,
        cornerRadius: 6,
        paddingX: 6
    ))
    #expect(elements[0].content == chip.content)
    #expect(elements[1] == RenderElement(.dot(size: 6, color: ctx.tokens.danger), tooltip: "2 window operations failed"))
    #expect(elements[1].tooltip == "2 window operations failed")
    #expect(elements[2] == RenderElement(.symbol("pause.fill", size: 16, color: ctx.tokens.textFaint), weight: .regular))
}

@Test @MainActor
func pausedWithNoWorkspacesStillShowsPauseIcon() {
    let state = BarState(
        workspace: WorkspaceSnapshot(available: true, paused: true, occupied: [], displays: [])
    )
    let ctx = nativeContext(state: state)
    #expect(WorkspacesModule.render(ctx) == [
        RenderElement(.symbol("pause.fill", size: 16, color: ctx.tokens.textFaint), weight: .regular),
    ])
}

@Test @MainActor
func hoverRegionCoversErrorDotForTooltip() throws {
    var config = Config()
    config.modules.workspaces.appIcons = .none
    config.modules.workspaces.pinned = ["1"]
    let state = BarState(
        workspace: WorkspaceSnapshot(
            available: true,
            paused: false,
            occupied: [],
            displays: [],
            lastError: "2 window operations failed"
        )
    )
    let ctx = nativeContext(config: config, state: state)
    let elements = WorkspacesModule.render(ctx)
    try #require(elements.count == 2)
    let resolved = config.resolve()
    let laidOut = BarLayout.layoutBar(
        sections: BarSections(left: [PillModel(key: "workspaces", elements: elements)]),
        errorBadge: nil,
        bar: resolved.bar,
        pill: resolved.pill,
        resolved: resolved,
        geometry: BarScreenGeometry(width: 800, auxTopLeftMaxX: nil, auxTopRightMinX: nil),
        text: TextRenderer()
    )
    let regions = BarHoverController.regions(for: laidOut)
    try #require(regions.count == 1)
    #expect(regions[0].message == "2 window operations failed")
    let dot = laidOut[0].elements[1]
    let centerX = laidOut[0].frame.minX + dot.contentX + dot.contentWidth / 2
    #expect(regions[0].rect.contains(CGPoint(x: centerX, y: laidOut[0].frame.midY)))
    #expect(regions[0].rect.midY == laidOut[0].frame.midY)
    #expect(abs(regions[0].anchorX - Double(centerX)) < 0.001)
}
