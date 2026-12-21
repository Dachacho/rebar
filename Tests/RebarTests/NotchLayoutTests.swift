import AppKit
import Testing
@testable import Rebar

private let notchFont = ResolvedFont(name: "SF Mono", size: 13, weight: .regular)

private let notchColor = ColorPair(dark: .black, light: .black)

private func notchText(_ string: String) -> RenderElement {
    RenderElement(.text(string, font: notchFont, color: notchColor))
}

private func notchPill(_ key: String, _ string: String) -> PillModel {
    PillModel(key: key, elements: [notchText(string)])
}

@MainActor
private func notchLayout(
    sections: BarSections,
    bar: BarConfig = BarConfig(),
    geometry: BarScreenGeometry
) -> (pills: [LaidOutPill], resolved: ResolvedConfig) {
    let config = Config(bar: bar)
    let resolved = config.resolve()
    let pills = BarLayout.layoutBar(
        sections: sections,
        errorBadge: nil,
        bar: bar,
        pill: PillConfig(),
        resolved: resolved,
        geometry: geometry,
        text: TextRenderer()
    )
    return (pills, resolved)
}

private func pill(_ pills: [LaidOutPill], key: String) -> LaidOutPill? {
    pills.first { $0.model.key == key }
}

private func texts(_ item: LaidOutPill?) -> [String] {
    guard let item else { return [] }
    return item.model.elements.compactMap { element in
        if case let .text(string, _, _) = element.content { return string }
        return nil
    }
}

@MainActor
@Suite("Notch and overflow layout")
struct NotchLayoutTests {
    @Test func simulatedNotchGeometryCentersCutout() {
        let geometry = BarScreenGeometry.simulatedNotch(width: 1000)
        #expect(geometry.width == 1000)
        #expect(geometry.auxTopLeftMaxX == 400)
        #expect(geometry.auxTopRightMinX == 600)
        #expect(geometry.notchBounds(avoid: true)?.left == 400)
        #expect(geometry.notchBounds(avoid: false) == nil)
    }

    @Test func notchAvoidClampsLeftRightAndMovesCenterRight() throws {
        let sections = BarSections(
            left: [notchPill("workspaces", "1 2 3"), notchPill("now_playing", "Song")],
            center: [notchPill("center", "CENTER")],
            right: [notchPill("front_app", "Safari"), notchPill("clock", "12:30")]
        )
        let geometry = BarScreenGeometry.simulatedNotch(width: 1000)
        let result = notchLayout(sections: sections, bar: BarConfig(notch: .avoid), geometry: geometry)
        let left = try #require(pill(result.pills, key: "workspaces"))
        let nowPlaying = try #require(pill(result.pills, key: "now_playing"))
        let right = try #require(pill(result.pills, key: "front_app"))
        let clock = try #require(pill(result.pills, key: "clock"))
        let center = try #require(pill(result.pills, key: "center"))

        #expect(left.frame.maxX <= 400)
        #expect(nowPlaying.frame.maxX <= 400)
        #expect(right.frame.minX >= 600)
        #expect(clock.frame.minX >= 600)
        #expect(center.frame.minX >= 600)
        #expect(center.frame.maxX <= right.frame.minX - Config().bar.gap + 0.001)
    }

    @Test func notchIgnoreLeavesCenterCentered() throws {
        let sections = BarSections(
            left: [notchPill("workspaces", "1 2 3")],
            center: [notchPill("center", "CENTER")],
            right: [notchPill("clock", "12:30")]
        )
        let geometry = BarScreenGeometry.simulatedNotch(width: 1000)
        let result = notchLayout(sections: sections, bar: BarConfig(notch: .ignore), geometry: geometry)
        let center = try #require(pill(result.pills, key: "center"))
        #expect(abs(center.frame.midX - 500) < 0.5)
    }

    @Test func overflowTruncatesNowPlayingBeforeFrontApp() throws {
        let longTrack = "Artist – A Very Long Track Title That Must Shrink First"
        let sections = BarSections(
            left: [notchPill("now_playing", longTrack)],
            right: [notchPill("front_app", "Safari"), notchPill("clock", "12:30")]
        )
        let wide = BarScreenGeometry(width: 1200)
        let wild = notchLayout(sections: sections, geometry: wide)
        let fullNP = try #require(pill(wild.pills, key: "now_playing"))
        let front = try #require(pill(wild.pills, key: "front_app"))
        let compact = notchLayout(sections: sections, geometry: BarScreenGeometry(width: 420))
        let np = try #require(pill(compact.pills, key: "now_playing"))
        let fa = try #require(pill(compact.pills, key: "front_app"))
        #expect(np.frame.width < fullNP.frame.width)
        #expect(fa.frame.width == front.frame.width)
        #expect(texts(np).first?.hasSuffix("…") == true)
        #expect(texts(fa) == ["Safari"])

        // Narrower still: now_playing is gone and front_app is truncated next.
        let tight = notchLayout(sections: sections, geometry: BarScreenGeometry(width: 120))
        let tightFront = try #require(pill(tight.pills, key: "front_app"))
        #expect(pill(tight.pills, key: "now_playing") == nil)
        let frontText = try #require(texts(tightFront).first)
        #expect(frontText.count < "Safari".count)
        #expect(frontText.hasSuffix("…"))
    }

    @Test func overflowWithNotchKeepsSectionsOnTheirSide() throws {
        let sections = BarSections(
            left: [notchPill("workspaces", "1 2 3 4 5 6 7 8 9 10"), notchPill("now_playing", "A long now playing label")],
            center: [notchPill("center", "CENTER")],
            right: [notchPill("front_app", "Safari"), notchPill("clock", "12:30")]
        )
        let geometry = BarScreenGeometry.simulatedNotch(width: 640)
        let result = notchLayout(sections: sections, bar: BarConfig(notch: .avoid), geometry: geometry)
        for item in result.pills where ["workspaces", "now_playing"].contains(item.model.key) {
            #expect(item.frame.maxX <= geometry.auxTopLeftMaxX! + 0.001)
        }
        for item in result.pills where ["front_app", "clock", "center"].contains(item.model.key) {
            #expect(item.frame.minX >= geometry.auxTopRightMinX! - 0.001)
        }
    }

    @Test func shortenedCharactersKeepEllipsis() {
        #expect(OverflowLayout.shortened("abc") == "ab…")
        #expect(OverflowLayout.shortened("ab…") == "a…")
        #expect(OverflowLayout.shortened("a…") == "")
        #expect(OverflowLayout.shortened("a") == "")
        #expect(OverflowLayout.shortened("…") == "")
    }
}

@MainActor
@Suite("Two-display placement")
struct ScreenPlacementTests {
    @Test func popupClampsInsideRightScreen() {
        let screen = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        let nearRight = ScreenGeometry.popupFrame(
            moduleFrame: CGRect(x: 1880, y: 0, width: 20, height: 28),
            popupSize: CGSize(width: 200, height: 150),
            barHeight: 28,
            screenFrame: screen
        )
        #expect(nearRight.maxX == screen.maxX - 8)
        #expect(abs(nearRight.minY - (1080 - 28 - 6 - 150)) < 0.001)
        #expect(nearRight.width == 200)

        let nearLeft = ScreenGeometry.popupFrame(
            moduleFrame: CGRect(x: 0, y: 0, width: 20, height: 28),
            popupSize: CGSize(width: 200, height: 150),
            barHeight: 28,
            screenFrame: screen
        )
        #expect(nearLeft.minX == 1448)

        let centered = ScreenGeometry.popupFrame(
            moduleFrame: CGRect(x: 950, y: 0, width: 20, height: 28),
            popupSize: CGSize(width: 200, height: 150),
            barHeight: 28,
            screenFrame: screen
        )
        #expect(abs(centered.midX - (1440 + 960)) < 0.001)
    }

    @Test func settingsFrameCentersAndShrinksOnActiveScreen() {
        let visible = CGRect(x: 1440, y: 25, width: 1920, height: 1030)
        let frame = ScreenGeometry.centeredFrame(size: ScreenGeometry.settingsDefaultSize, in: visible)
        #expect(frame.size == CGSize(width: 720, height: 520))
        #expect(frame.midX == visible.midX)
        #expect(frame.midY == visible.midY)

        let tiny = CGRect(x: 0, y: 0, width: 500, height: 400)
        let shrunk = ScreenGeometry.centeredFrame(size: ScreenGeometry.settingsDefaultSize, in: tiny)
        #expect(shrunk.size == CGSize(width: 500, height: 400))
        #expect(shrunk.midX == tiny.midX)
    }

    @Test func screenIndexFindsScreenContainingPoint() {
        let frames = [
            CGRect(x: 0, y: 0, width: 1440, height: 900),
            CGRect(x: 1440, y: 0, width: 1920, height: 1080),
        ]
        #expect(ScreenGeometry.screenIndex(containing: CGPoint(x: 100, y: 100), frames: frames) == 0)
        #expect(ScreenGeometry.screenIndex(containing: CGPoint(x: 2000, y: 100), frames: frames) == 1)
        #expect(ScreenGeometry.screenIndex(containing: CGPoint(x: 5000, y: 100), frames: frames) == nil)
    }
}
