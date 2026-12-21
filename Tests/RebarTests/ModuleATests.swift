import Foundation
import Testing
@testable import Rebar

private let moduleADisplay = DisplayInfo(uuid: "D1", name: "Built-in", isMain: true)
private let moduleASecondaryDisplay = DisplayInfo(uuid: "D2", name: "External", isMain: false)
private let moduleAFixedDate = Date(timeIntervalSince1970: 1_700_000_000)

private func moduleAContext(
    config: Config = Config(),
    state: BarState = BarState(),
    display: DisplayInfo = moduleADisplay
) -> ModuleContext {
    ModuleContext(
        config: config,
        resolved: config.resolve(),
        state: state,
        now: moduleAFixedDate,
        appearance: .dark,
        display: display
    )
}

private func moduleAChips(_ elements: [RenderElement]) -> [RenderElement] {
    elements.filter { element in
        if case .chip = element.content { return true }
        return false
    }
}

private func moduleAChipStyle(
    _ element: RenderElement
) -> (background: ColorPair?, cornerRadius: Double, paddingX: Double)? {
    guard case let .chip(_, background: background, cornerRadius: radius, paddingX: padding) = element.content else {
        return nil
    }
    return (background, radius, padding)
}

private func moduleAChipChildren(_ element: RenderElement) -> [RenderElement] {
    guard case let .chip(children, background: _, cornerRadius: _, paddingX: _) = element.content else {
        return []
    }
    return children
}

private func moduleAChipText(_ element: RenderElement) -> String? {
    for child in moduleAChipChildren(element) {
        if case let .text(string, font: _, color: _) = child.content {
            return string
        }
    }
    return nil
}

private func moduleAChipTextColor(_ element: RenderElement) -> ColorPair? {
    for child in moduleAChipChildren(element) {
        if case let .text(_, font: _, color: color) = child.content {
            return color
        }
    }
    return nil
}

private func moduleAChipMarker(_ element: RenderElement) -> WorkspaceChipMarker? {
    element.workspaceChip
}

private func moduleASeparatorFont(_ context: ModuleContext) -> ResolvedFont {
    ModuleSupport.style(common: context.config.modules.separator.common, ctx: context).font
}

@MainActor
@Suite("Modules A")
struct ModuleATests {
    // MARK: - Workspaces

    @Test func workspacesUnavailableRendersFaintDot() {
        let ctx = moduleAContext()
        let elements = WorkspacesModule.render(ctx)
        #expect(elements == [RenderElement(.dot(size: 6, color: ctx.tokens.textFaint))])
    }

    @Test func workspacesHiddenReturnsEmpty() {
        var config = Config()
        config.modules.workspaces.common.hidden = true
        let state = BarState(
            workspace: WorkspaceSnapshot(
                available: true,
                paused: false,
                occupied: [WorkspaceEntry(id: "1", apps: [])],
                displays: []
            )
        )
        #expect(WorkspacesModule.render(moduleAContext(config: config, state: state)).isEmpty)
        #expect(WorkspacesModule.render(moduleAContext(config: config)).isEmpty)
    }

    @Test func workspacesOccupiedPinnedAndActive() throws {
        var config = Config()
        config.modules.workspaces.pinned = ["2"]
        config.modules.workspaces.appIcons = .none
        let state = BarState(
            workspace: WorkspaceSnapshot(
                available: true,
                paused: false,
                occupied: [
                    WorkspaceEntry(id: "1", apps: []),
                    WorkspaceEntry(id: "3", apps: []),
                ],
                displays: [
                    DisplayWorkspaceStatus(displayUUID: "D1", activeWorkspace: "3"),
                    DisplayWorkspaceStatus(displayUUID: "D2", activeWorkspace: "1"),
                ]
            )
        )
        let ctx = moduleAContext(config: config, state: state)
        let elements = WorkspacesModule.render(ctx)
        try #require(elements.count == 3)

        let chips = moduleAChips(elements)
        try #require(chips.count == 3)
        #expect(chips.compactMap { moduleAChipText($0) } == ["1", "2", "3"])

        // Display D1 is active on "3"; "1" is active on the other display.
        // The active capsule is the renderer's own layer now; chips stay background-free.
        #expect(moduleAChipStyle(chips[0])?.background == nil)
        #expect(moduleAChipStyle(chips[1])?.background == nil)
        #expect(moduleAChipStyle(chips[2])?.background == nil)
        #expect(moduleAChipStyle(chips[2])?.cornerRadius == ctx.resolved.pill.radius)
        #expect(moduleAChipStyle(chips[2])?.paddingX == 6)
        #expect(chips.map(\.rim) == [ctx.tokens.pillBorder, nil, nil]) // visible on the other display
        #expect(moduleAChipMarker(chips[0]) == WorkspaceChipMarker(id: "1", isActive: false))
        #expect(moduleAChipMarker(chips[1]) == WorkspaceChipMarker(id: "2", isActive: false))
        #expect(moduleAChipMarker(chips[2]) == WorkspaceChipMarker(id: "3", isActive: true))
        #expect(moduleAChipTextColor(chips[0]) == ctx.tokens.textMuted)
        #expect(moduleAChipTextColor(chips[1]) == ctx.tokens.textFaint)
        #expect(moduleAChipTextColor(chips[2]) == ctx.tokens.accentText)
    }

    @Test func workspacesHighlightsOwnDisplay() throws {
        var config = Config()
        config.modules.workspaces.pinned = ["2"]
        config.modules.workspaces.appIcons = .none
        let state = BarState(
            workspace: WorkspaceSnapshot(
                available: true,
                paused: false,
                occupied: [
                    WorkspaceEntry(id: "1", apps: []),
                    WorkspaceEntry(id: "3", apps: []),
                ],
                displays: [
                    DisplayWorkspaceStatus(displayUUID: "D1", activeWorkspace: "3"),
                    DisplayWorkspaceStatus(displayUUID: "D2", activeWorkspace: "1"),
                ]
            )
        )
        let ctx = moduleAContext(config: config, state: state, display: moduleASecondaryDisplay)
        let chips = moduleAChips(WorkspacesModule.render(ctx))
        try #require(chips.count == 3)
        #expect(moduleAChipStyle(chips[0])?.background == nil)
        #expect(moduleAChipStyle(chips[2])?.background == nil)
        #expect(moduleAChipMarker(chips[0]) == WorkspaceChipMarker(id: "1", isActive: true))
        #expect(moduleAChipMarker(chips[2]) == WorkspaceChipMarker(id: "3", isActive: false))
        #expect(moduleAChipTextColor(chips[0]) == ctx.tokens.accentText)
        #expect(moduleAChipTextColor(chips[2]) == ctx.tokens.textMuted)
    }

    @Test func workspacesPausedDimsWithoutAccent() throws {
        var config = Config()
        config.modules.workspaces.appIcons = .none
        let state = BarState(
            workspace: WorkspaceSnapshot(
                available: true,
                paused: true,
                occupied: [WorkspaceEntry(id: "4", apps: [])],
                displays: [DisplayWorkspaceStatus(displayUUID: "D1", activeWorkspace: "4")]
            )
        )
        let ctx = moduleAContext(config: config, state: state)
        let chips = moduleAChips(WorkspacesModule.render(ctx))
        try #require(chips.count == 1)
        #expect(moduleAChipStyle(chips[0])?.background == nil)
        #expect(moduleAChipMarker(chips[0]) == WorkspaceChipMarker(id: "4", isActive: false))
        #expect(moduleAChipTextColor(chips[0]) == ctx.tokens.textFaint)
        #expect(moduleAChipText(chips[0]) == "4")
    }

    @Test func workspacesShowAllRendersTen() {
        var config = Config()
        config.modules.workspaces.show = .all
        config.modules.workspaces.appIcons = .none
        let state = BarState(
            workspace: WorkspaceSnapshot(available: true, paused: false, occupied: [], displays: [])
        )
        let elements = WorkspacesModule.render(moduleAContext(config: config, state: state))
        let chips = moduleAChips(elements)
        #expect(chips.count == 10)
        #expect(elements.count == 10)
        #expect(chips.compactMap { moduleAChipText($0) } == (1...10).map { String($0) })
    }

    @Test func workspacesLabelNoneFallsBackToIdsWithoutIcons() throws {
        var config = Config()
        config.modules.workspaces.label = .none
        config.modules.workspaces.appIcons = .none
        config.modules.workspaces.pinned = ["1", "2"]
        let state = BarState(
            workspace: WorkspaceSnapshot(available: true, paused: false, occupied: [], displays: [])
        )
        let chips = moduleAChips(WorkspacesModule.render(moduleAContext(config: config, state: state)))
        try #require(chips.count == 2)
        #expect(chips.compactMap { moduleAChipText($0) } == ["1", "2"])
        #expect(chips.allSatisfy { moduleAChipStyle($0)?.background == nil })
    }

    @Test func workspacesAppIconsLimitedByMaxIcons() throws {
        var config = Config()
        config.modules.workspaces.label = .none
        config.modules.workspaces.appIcons = .all
        config.modules.workspaces.maxIcons = 2
        let apps = (1...5).map { WorkspaceApp(pid: Int32($0), launchedAt: nil) }
        let state = BarState(
            workspace: WorkspaceSnapshot(
                available: true,
                paused: false,
                occupied: [WorkspaceEntry(id: "1", apps: apps)],
                displays: []
            )
        )
        let chips = moduleAChips(WorkspacesModule.render(moduleAContext(config: config, state: state)))
        try #require(chips.count == 1)
        #expect(moduleAChipChildren(chips[0]) == [
            RenderElement(.appIcon(pid: 1, size: 16), opacity: 0.7),
            RenderElement(.appIcon(pid: 2, size: 16), opacity: 0.7),
        ])
    }

    @Test func workspacesOccupiedWithNothingVisibleReturnsEmpty() {
        let state = BarState(
            workspace: WorkspaceSnapshot(available: true, paused: false, occupied: [], displays: [])
        )
        #expect(WorkspacesModule.render(moduleAContext(state: state)).isEmpty)
    }

    @Test func workspacesWrapsCommonBackground() throws {
        var config = Config()
        config.modules.workspaces.appIcons = .none
        config.modules.workspaces.pinned = ["1"]
        let custom = ColorPair(both: RGBA(r: 0.1, g: 0.2, b: 0.3))
        config.modules.workspaces.common.background = custom
        config.modules.workspaces.common.paddingX = 5
        let state = BarState(
            workspace: WorkspaceSnapshot(available: true, paused: false, occupied: [], displays: [])
        )
        let elements = WorkspacesModule.render(moduleAContext(config: config, state: state))
        try #require(elements.count == 1)
        guard case let .chip(children, background, cornerRadius, paddingX) = elements[0].content else {
            Issue.record("expected wrapped chip")
            return
        }
        #expect(background == custom)
        #expect(cornerRadius == 6)
        #expect(paddingX == 5)
        #expect(children.count == 1)
    }

    // MARK: - Front app

    @Test func frontAppHidesWhenMissingOrHidden() {
        #expect(FrontAppModule.render(moduleAContext()).isEmpty)

        var config = Config()
        config.modules.frontApp.common.hidden = true
        let state = BarState(frontApp: FrontAppInfo(name: "Safari", bundleID: "com.apple.Safari", pid: 42))
        #expect(FrontAppModule.render(moduleAContext(config: config, state: state)).isEmpty)
    }

    @Test func frontAppTruncatesAndTogglesIcon() {
        var config = Config()
        config.modules.frontApp.maxChars = 10
        config.modules.frontApp.icon = true
        let state = BarState(frontApp: FrontAppInfo(name: "A very long application name", bundleID: nil, pid: 42))
        let ctx = moduleAContext(config: config, state: state)
        let font = ResolvedFont(name: "system", size: 13, weight: .regular)
        #expect(FrontAppModule.render(ctx) == [
            RenderElement(.appIcon(pid: 42, size: 16)),
            RenderElement(.text("A very lo…", font: font, color: ctx.tokens.text)),
        ])

        config.modules.frontApp.icon = false
        #expect(FrontAppModule.render(moduleAContext(config: config, state: state)) == [
            RenderElement(.text("A very lo…", font: font, color: ctx.tokens.text)),
        ])

        // Short names pass through unchanged.
        let short = BarState(frontApp: FrontAppInfo(name: "Terminal", bundleID: nil, pid: 7))
        #expect(FrontAppModule.render(moduleAContext(config: config, state: short)) == [
            RenderElement(.text("Terminal", font: font, color: ctx.tokens.text)),
        ])
    }

    // MARK: - Separator

    @Test func separatorUsesGlyphAndFaintColor() {
        let ctx = moduleAContext()
        let expected = RenderElement(
            .text(
                "│",
                font: ResolvedFont(name: "system", size: 13, weight: .regular),
                color: ctx.tokens.textFaint
            )
        )
        #expect(SeparatorModule.render(ctx) == [expected])
    }

    @Test func separatorRespectsCommonOverridesAndHidden() {
        var config = Config()
        let custom = ColorPair(both: RGBA(r: 0.9, g: 0.1, b: 0.2))
        config.modules.separator.glyph = "|"
        config.modules.separator.common.color = custom
        config.modules.separator.common.fontSize = 11
        let ctx = moduleAContext(config: config)
        let expected = RenderElement(
            .text("|", font: moduleASeparatorFont(ctx), color: custom)
        )
        #expect(moduleASeparatorFont(ctx) == ResolvedFont(name: "system", size: 11, weight: .regular))
        #expect(SeparatorModule.render(ctx) == [expected])

        config.modules.separator.common.hidden = true
        #expect(SeparatorModule.render(moduleAContext(config: config)).isEmpty)
    }

    // MARK: - Spacer

    @Test func spacerRendersFixedSpaceAndHonorsHidden() {
        #expect(SpacerModule.render(moduleAContext()) == [RenderElement(.space(8))])

        var config = Config()
        config.modules.spacer.common.hidden = true
        #expect(SpacerModule.render(moduleAContext(config: config)).isEmpty)
    }
}
