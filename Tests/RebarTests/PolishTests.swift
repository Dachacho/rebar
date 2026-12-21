import Darwin
import Foundation
import Testing
@testable import Rebar

@Test func batteryGaugeFillTracksLevel() {
    #expect(BatteryGauge.fillWidth(level: 0, track: 18) == 0)
    #expect(BatteryGauge.fillWidth(level: 0.01, track: 18) == 1.5)
    #expect(BatteryGauge.fillWidth(level: 0.5, track: 18) == 9)
    #expect(BatteryGauge.fillWidth(level: 1.2, track: 18) == 18)
    #expect(BatteryGauge.fillWidth(level: .nan, track: 18) == 0)
}

@Test @MainActor func hoverTargetsPadIntoTheGapWithoutOverlapping() {
    let rect = CGRect(x: 100, y: 3, width: 40, height: 22)
    #expect(BarRenderer.padded(rect, gap: 16) == CGRect(x: 94, y: 3, width: 52, height: 22))
    #expect(BarRenderer.padded(rect, gap: 4) == CGRect(x: 98, y: 3, width: 44, height: 22))
    #expect(BarRenderer.padded(rect, gap: 0) == rect)
}

@Test @MainActor func processCPUIsMeasuredInRealTime() throws {
    let sampler = ProcessSampler()
    let start = Date()
    _ = sampler.sampleCPU(now: start)
    var before = rusage()
    getrusage(RUSAGE_SELF, &before)
    var sink = 0.0
    while Date().timeIntervalSince(start) < 0.3 { sink += sin(sink) + 1 }
    var after = rusage()
    getrusage(RUSAGE_SELF, &after)
    let end = Date()
    let mine = try #require(sampler.sampleCPU(now: end).usages.first { $0.pid == getpid() })
    func seconds(_ r: rusage) -> Double {
        Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6
    }
    let expected = (seconds(after) - seconds(before)) / end.timeIntervalSince(start) * 100
    #expect(sink > 0)
    #expect(mine.value > expected * 0.7 && mine.value < expected * 1.4)
}

@MainActor
private func polishContext(config: Config, state: BarState) -> ModuleContext {
    ModuleContext(
        config: config, resolved: config.resolve(), state: state, now: Date(timeIntervalSince1970: 0),
        appearance: .dark, display: DisplayInfo(uuid: "TEST", name: "Test", isMain: true)
    )
}

@Test @MainActor
func readingStaysOneRunWithoutALabelOrWithACustomColor() {
    var state = BarState()
    state.cpuPercent = 8
    for format in ["{value}%", "C{value}", "idle"] {
        var config = Config()
        config.modules.cpu.format = format
        #expect(CpuModule.render(polishContext(config: config, state: state)).count == 1)
    }
    var colored = Config()
    colored.modules.cpu.common.color = ColorPair(both: .white)
    let elements = CpuModule.render(polishContext(config: colored, state: state))
    #expect(elements == [ModuleSupport.text("CPU 8%", style: ModuleSupport.style(common: colored.modules.cpu.common, ctx: polishContext(config: colored, state: state)))])
}
