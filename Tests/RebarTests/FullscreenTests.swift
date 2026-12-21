import CoreGraphics
import Testing
@testable import Rebar

@Suite struct FullscreenTests {
    private let ownPID: Int32 = 4242
    private let displayA = DisplayFootprint(id: "A", bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080))
    private let displayB = DisplayFootprint(id: "B", bounds: CGRect(x: 1920, y: 0, width: 2560, height: 1440))

    private func covered(_ windows: [WindowFootprint], displays: [DisplayFootprint]? = nil) -> Set<String> {
        FullscreenDetector.coveredDisplays(
            displays: displays ?? [displayA],
            windows: windows,
            ownPID: ownPID
        )
    }

    @Test func normalWindowIsNotFullscreen() {
        let window = WindowFootprint(
            ownerPID: 100,
            layer: 0,
            bounds: CGRect(x: 120, y: 90, width: 1200, height: 800)
        )
        #expect(covered([window]).isEmpty)
    }

    @Test func windowCoveringDisplayBoundsIsFullscreen() {
        let window = WindowFootprint(ownerPID: 100, layer: 0, bounds: displayA.bounds)
        #expect(covered([window]) == ["A"])
    }

    @Test func otherDisplaysWindowDoesNotHideThisDisplay() {
        let window = WindowFootprint(ownerPID: 100, layer: 0, bounds: displayB.bounds)
        #expect(covered([window], displays: [displayA]).isEmpty)
        #expect(covered([window], displays: [displayA, displayB]) == ["B"])
    }

    @Test func nonZeroLayerIsIgnored() {
        // Menu bar, Dock, wallpaper helpers and overlays live above layer 0.
        for layer in [1, 24, 25, 1000] {
            let window = WindowFootprint(ownerPID: 100, layer: layer, bounds: displayA.bounds)
            #expect(covered([window]).isEmpty)
        }
    }

    @Test func ownPIDIsIgnored() {
        let window = WindowFootprint(ownerPID: ownPID, layer: 0, bounds: displayA.bounds)
        #expect(covered([window]).isEmpty)
    }

    @Test func partialSizeWindowIsIgnored() {
        let shorter = WindowFootprint(
            ownerPID: 100,
            layer: 0,
            bounds: CGRect(x: 0, y: 0, width: 1920, height: 1052)
        )
        let narrower = WindowFootprint(
            ownerPID: 100,
            layer: 0,
            bounds: CGRect(x: 0, y: 0, width: 1600, height: 1080)
        )
        #expect(covered([shorter, narrower]).isEmpty)
    }

    @Test func subPointRoundingIsTolerated() {
        let rounded = WindowFootprint(
            ownerPID: 100,
            layer: 0,
            bounds: CGRect(x: -0.5, y: -0.5, width: 1921, height: 1081)
        )
        #expect(covered([rounded]) == ["A"])
    }

    @Test func oversizedWindowCoveringBothDisplaysHidesBoth() {
        let spanning = WindowFootprint(
            ownerPID: 100,
            layer: 0,
            bounds: CGRect(x: 0, y: 0, width: 4480, height: 1440)
        )
        #expect(covered([spanning], displays: [displayA, displayB]) == ["A", "B"])
    }

    @Test func transparentWindowIsIgnored() {
        let invisible = WindowFootprint(ownerPID: 100, layer: 0, bounds: displayA.bounds, alpha: 0)
        #expect(covered([invisible]).isEmpty)
    }

    @Test func negativeLayerIsIgnored() {
        let desktop = WindowFootprint(ownerPID: 100, layer: -2_147_483_623, bounds: displayA.bounds)
        #expect(covered([desktop]).isEmpty)
    }

    @Test func degenerateDisplayBoundsAreNotCovered() {
        let emptyDisplay = DisplayFootprint(id: "EMPTY", bounds: .zero)
        let window = WindowFootprint(ownerPID: 100, layer: 0, bounds: CGRect(x: -10, y: -10, width: 100, height: 100))
        #expect(covered([window], displays: [emptyDisplay]).isEmpty)
    }

    @Test func justOutsideToleranceIsIgnored() {
        let shifted = WindowFootprint(
            ownerPID: 100,
            layer: 0,
            bounds: CGRect(x: 0, y: 2, width: 1920, height: 1078)
        )
        #expect(covered([shifted]).isEmpty)
    }
}
