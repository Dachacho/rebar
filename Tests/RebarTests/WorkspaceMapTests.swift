import Foundation
import Testing
@testable import Rebar

/// Decision 59: the workspace row is a map. Targets hold still, and it never disappears.
@MainActor
@Suite("Workspace map")
struct WorkspaceMapTests {
    private let text = TextRenderer()

    private func sections(
        _ source: String = "", occupied: Int, apps: Int = 3, active: Int = 1, privacy: Bool = false, order: [String] = []
    ) throws -> (BarSections, ResolvedConfig) {
        let config = try ConfigLoader.decode("version = 1\n" + source)
        var state = BarState()
        state.workspace = WorkspaceSnapshot(
            available: true,
            occupied: (1...occupied).map { id in
                WorkspaceEntry(id: String(id), apps: (0..<apps).map { WorkspaceApp(pid: Int32(1000 + $0)) })
            },
            displays: [DisplayWorkspaceStatus(displayUUID: "D1", activeWorkspace: String(active))]
        )
        state.workspaceOrder = order
        state.privacyMode = privacy
        state.frontApp = FrontAppInfo(name: "Safari", pid: 1000)
        let context = ModuleContext(
            config: config, resolved: config.resolve(), state: state, now: Date(timeIntervalSince1970: 0),
            appearance: .dark, display: DisplayInfo(uuid: "D1", name: "Test", isMain: true)
        )
        return (SectionBuilder.build(layout: config.layout, context: context), context.resolved)
    }

    private func chips(_ built: (BarSections, ResolvedConfig), width: Double, notch: Bool = true) -> [LaidOutElement] {
        let pills = BarLayout.layoutBar(
            sections: built.0, errorBadge: nil, bar: built.1.bar, pill: built.1.pill, resolved: built.1,
            geometry: notch ? .simulatedNotch(width: width) : BarScreenGeometry(width: width), text: text
        )
        return pills.first { $0.model.key == "workspaces" }?.elements.filter { $0.element.workspaceChip != nil } ?? []
    }

    private func ids(_ chips: [LaidOutElement]) -> [String] { chips.compactMap { $0.element.workspaceChip?.id } }

    private func icons(_ chip: LaidOutElement) -> Int {
        chip.children.filter { if case .appIcon = $0.element.content { return true }; return false }.count
    }

    @Test(arguments: [1, 3]) func switchingMovesNoTarget(maxIcons: Int) throws {
        let source = "[modules.workspaces]\nmax_icons = \(maxIcons)\n"
        // 1440 also covers the crowded case, where icons have been dropped to fit.
        let frames = try (1...8).map { active in
            chips(try sections(source, occupied: 8, active: active), width: 1440).map { [$0.x, $0.width] }
        }
        #expect(frames[0].count == 8)
        #expect(frames.allSatisfy { $0 == frames[0] })
    }

    @Test(arguments: [1280.0, 1440, 1512, 1728]) func crowdedNotchKeepsEveryWorkspace(width: Double) throws {
        for occupied in [6, 8, 10] {
            for maxIcons in 1...3 {
                let built = try sections("[modules.workspaces]\nmax_icons = \(maxIcons)\n", occupied: occupied)
                #expect(chips(built, width: width).count == occupied)
            }
        }
    }

    @Test func iconsGoBeforeIdsAndTheActiveIdStaysLast() throws {
        let narrow = chips(try sections(occupied: 10, active: 7), width: 700)
        #expect(ids(narrow).contains("7"))
        #expect(ids(narrow).count < 10)
        #expect(narrow.allSatisfy { icons($0) == 0 })
        #expect(ids(chips(try sections(occupied: 10, active: 7), width: 300)) == ["7"])
    }

    @Test func notchPressureOnTheLeftLeavesTheFrontAppAlone() throws {
        let built = try sections("[modules.workspaces]\nmax_icons = 3\n", occupied: 10)
        let pills = BarLayout.layoutBar(
            sections: built.0, errorBadge: nil, bar: built.1.bar, pill: built.1.pill, resolved: built.1,
            geometry: .simulatedNotch(width: 1440), text: text
        )
        let app = try #require(pills.first { $0.model.key == "front_app" })
        guard case .text(let name, _, _) = app.elements[0].element.content else {
            Issue.record("no app name")
            return
        }
        #expect(name == "Safari")
    }

    @Test func privacyNeverLeavesBlankTargets() throws {
        let built = try sections("[modules.workspaces]\nlabel = \"none\"\n", occupied: 4, privacy: true)
        for chip in chips(built, width: 1440) {
            #expect(icons(chip) == 0)
            #expect(chip.children.count == 1)
            #expect(chip.width > 12)
        }
    }

    @Test func slotsAfterTenAreLetteredWorkspaces() {
        let slot = #"[{"id": 1, "weight": 1, "binding": {"state": "Bound", "app": {"pid": 11, "launched_at": 1}, "window_id": 5}}]"#
        let slots = [slot] + Array(repeating: "[]", count: 9) + [slot]
        let state = #"{"active": [["Main", 1]], "slots": [\#(slots.joined(separator: ","))], "floating": []}"#
        let snapshot = SpacemanParser.snapshot(
            stateJSON: Data(state.utf8), debugJSON: Data(#"{"displays": [], "tiles": []}"#.utf8), statusJSON: nil
        )
        #expect(snapshot.occupied.map(\.id) == ["1", "A"])
    }

    @Test func spacemanOrderComesFirst() throws {
        let built = try sections(occupied: 5, order: ["4", "Q", "2"])
        #expect(ids(chips(built, width: 1440)) == ["4", "2", "1", "3", "5"])
        let config = SpacemanGapsReader.parse("[settings]\nworkspace_order = [3, 1, \"Q\"]\n")
        #expect(config?.workspaceOrder == ["3", "1", "Q"])
        #expect(SpacemanGapsReader.parse("[settings]\n")?.workspaceOrder == [])
    }

    @Test func customAndFocusClickActionsResolve() throws {
        let config = try ConfigLoader.decode("""
        version = 1
        [modules.custom.build]
        on_click = "open com.apple.finder"
        [modules.focus]
        on_click = "none"
        """)
        #expect(ClickActionResolver.action(for: "custom.build", config: config) == .open("com.apple.finder"))
        #expect(ClickActionResolver.action(for: "custom.missing", config: config) == .none)
        #expect(ClickActionResolver.action(for: "focus", config: config) == .none)
    }

    @Test func privacyHidesProcessNamesInPopups() {
        let detail = RamDetail(
            usedBytes: 4, totalBytes: 8, compressedBytes: 1, swapUsedBytes: 0, swapTotalBytes: 0, pressure: .normal,
            topProcesses: [ProcessUsage(pid: 1, name: "Secret", value: 1)]
        )
        #expect(PopupDocuments.ram(detail).sections.count == 2)
        #expect(PopupDocuments.ram(detail, privacy: true).sections.map(\.title) == [nil])
    }
}
