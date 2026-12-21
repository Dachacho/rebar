import CoreGraphics
import Foundation
import Testing
@testable import Rebar

@MainActor
@Suite struct LayoutTests {
    private func pill(_ key: String, width: Double) -> PillModel {
        PillModel(key: key, elements: [RenderElement(.space(width))])
    }

    private func layout(
        _ sections: BarSections,
        config: Config = Config(),
        width: Double = 1_000,
        notch: (left: Double, right: Double)? = nil,
        errorBadge: String? = nil
    ) -> [LaidOutPill] {
        let geometry = BarScreenGeometry(
            width: width,
            auxTopLeftMaxX: notch?.left,
            auxTopRightMinX: notch?.right
        )
        return BarLayout.layoutBar(
            sections: sections,
            errorBadge: errorBadge,
            bar: config.bar,
            pill: config.pill,
            resolved: config.resolve(),
            geometry: geometry,
            text: TextRenderer()
        )
    }

    @Test func barLayoutUsesFourPointModuleGridAndInsets() throws {
        let sections = BarSections(
            left: [pill("a", width: 10), pill("b", width: 12)],
            center: [pill("m", width: 10)],
            right: [pill("r", width: 8)]
        )
        let laidOut = layout(sections)
        let byKey = Dictionary(uniqueKeysWithValues: laidOut.map { ($0.model.key, $0.frame) })

        let a = try #require(byKey["a"])
        let b = try #require(byKey["b"])
        let m = try #require(byKey["m"])
        let r = try #require(byKey["r"])
        #expect(a == CGRect(x: 16, y: 3, width: 10, height: 22))
        #expect(b == CGRect(x: 42, y: 3, width: 12, height: 22))
        #expect(b.minX - a.maxX == 16)
        #expect(m == CGRect(x: 495, y: 3, width: 10, height: 22))
        #expect(r == CGRect(x: 976, y: 3, width: 8, height: 22))
        #expect(Double(r.maxX) == 1_000 - 16)
        #expect(laidOut.allSatisfy { $0.cornerRadius == 6 && !$0.border })
    }

    @Test func workspaceChipsKeepTwelvePointSlotGap() throws {
        var config = Config()
        config.modules.workspaces.appIcons = .none
        let state = BarState(
            workspace: WorkspaceSnapshot(
                available: true,
                paused: false,
                occupied: [
                    WorkspaceEntry(id: "1", apps: []),
                    WorkspaceEntry(id: "2", apps: []),
                    WorkspaceEntry(id: "3", apps: []),
                ],
                displays: [DisplayWorkspaceStatus(displayUUID: "D1", activeWorkspace: "2")]
            )
        )
        let context = ModuleContext(
            config: config,
            resolved: config.resolve(),
            state: state,
            now: Date(timeIntervalSince1970: 1_700_000_000),
            appearance: .dark,
            display: DisplayInfo(uuid: "D1", name: "Built-in", isMain: true)
        )
        let elements = WorkspacesModule.render(context)
        #expect(elements.count == 5)
        #expect(elements[1] == RenderElement(.space(4)))
        #expect(elements[3] == RenderElement(.space(4)))

        let text = TextRenderer()
        let placed = BarLayout.layoutElements(elements, startingAt: 0, text: text).elements
        let digit = try #require(placed.first)
        let active = try #require(placed.dropFirst(2).first)
        let third = try #require(placed.dropFirst(4).first)

        // Unselected chip starts at the digit; the active capsule adds 6 pt padding per side.
        #expect(active.x - digit.x - digit.width == 12)
        #expect(active.width == digit.width + 12)
        #expect(third.x - active.x - active.width == 12)
        #expect(active.element.workspaceChip == WorkspaceChipMarker(id: "2", isActive: true))
        #expect(active.element.rim == nil)
    }

    @Test func notchAvoidMovesCenterOutOfNotch() throws {
        let sections = BarSections(center: [pill("m", width: 80)])
        let avoided = try #require(layout(sections, notch: (left: 360, right: 640)).first)
        #expect(avoided.frame.minX >= 640)
        #expect(Double(avoided.frame.maxX) <= 1_000 - 16)
        #expect(avoided.frame.minX == 772)

        var ignore = Config()
        ignore.bar.notch = .ignore
        let ignored = try #require(layout(sections, config: ignore, notch: (left: 360, right: 640)).first)
        #expect(ignored.frame.minX == 460)

        // A notch that does not intersect the preferred center leaves it alone.
        let clear = try #require(layout(sections, notch: (left: 0, right: 100)).first)
        #expect(clear.frame.minX >= 100)
    }

    @Test func errorBadgeSitsAtFarRightSeparatedByGap() throws {
        let config = Config()
        let sections = BarSections(right: [pill("r", width: 20)])
        let laidOut = layout(sections, config: config, errorBadge: "config error 3:5")
        let badge = try #require(laidOut.first { $0.model.key == BarLayout.errorBadgeKey })
        let right = try #require(laidOut.first { $0.model.key == "r" })

        #expect(badge.frame == CGRect(x: badge.frame.minX, y: 3, width: badge.frame.width, height: 22))
        #expect(Double(badge.frame.maxX) == 1_000 - 16)
        #expect(right.frame.maxX == badge.frame.minX - 16)

        let tokens = config.resolve().theme.tokens
        let chip = try #require(badge.model.elements.first)
        guard case let .chip(children, background, cornerRadius, paddingX) = chip.content else {
            Issue.record("expected error badge chip")
            return
        }
        #expect(background == tokens.pillBg)
        #expect(chip.rim == tokens.pillBorder)
        #expect(cornerRadius == config.pill.radius)
        #expect(paddingX == 6)
        #expect(children.count == 2)
        guard case let .symbol(name, size, color) = children[0].content,
              case let .text(label, _, textColor) = children[1].content else {
            Issue.record("expected danger icon + label")
            return
        }
        #expect(name == "exclamationmark.triangle.fill")
        #expect(size == config.bar.iconSize - 2)
        #expect(color == tokens.danger)
        #expect(label == "config error 3:5")
        #expect(textColor == tokens.danger)

        // Long messages are flattened and truncated to 24 characters with an ellipsis.
        let long = BarLayout.errorBadgeModel(
            text: "config error\nat a very long line and column position",
            resolved: config.resolve()
        )
        guard case let .chip(longChildren, _, _, _) = long.elements[0].content,
              case let .text(longLabel, _, _) = longChildren[1].content else {
            Issue.record("expected truncated error label")
            return
        }
        #expect(longLabel.count == BarLayout.errorBadgeMaxChars)
        #expect(longLabel.hasSuffix("…"))
        #expect(!longLabel.contains("\n"))
    }

    @Test func appearFadeUsesOneShotEaseOutTiming() throws {
        let fade = BarRenderer.makeAppearFade()
        #expect(fade.keyPath == "opacity")
        #expect(fade.duration == 0.15)
        #expect((fade.fromValue as? Double) == 0)
        #expect((fade.toValue as? Double) == 1)
        #expect(fade.timingFunction != nil)
    }
}
