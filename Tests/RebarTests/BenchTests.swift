import Darwin
import Testing
@testable import Rebar

private func benchSample(
    memoryBytes: UInt64 = 8_000_000,
    cpuNanoseconds: UInt64,
    wallNanoseconds: UInt64,
    childCPUNanoseconds: UInt64 = 0,
    childElapsedTicks: UInt64 = 0
) -> BarProcess.Sample {
    BarProcess.Sample(
        physFootprintBytes: memoryBytes,
        cpuTimeNanoseconds: cpuNanoseconds,
        wallTimeNanoseconds: wallNanoseconds,
        childCPUTimeNanoseconds: childCPUNanoseconds,
        childElapsedTicks: childElapsedTicks
    )
}

@Suite("Honest bench")
struct BenchTests {
    @Test func cpuPercentUsesWholeWindowDelta() {
        let first = benchSample(cpuNanoseconds: 1_000_000_000, wallNanoseconds: 10_000_000_000)
        let last = benchSample(cpuNanoseconds: 1_005_000_000, wallNanoseconds: 15_000_000_000)
        let cpu = BarProcess.cpuPercent(previous: first, current: last)
        #expect(abs(cpu - 0.1) < 1e-9)
    }

    @Test func cpuPercentIgnoresZeroWallDelta() {
        let first = benchSample(cpuNanoseconds: 1_000, wallNanoseconds: 10)
        let last = benchSample(cpuNanoseconds: 2_000, wallNanoseconds: 10)
        #expect(BarProcess.cpuPercent(previous: first, current: last) == 0)
    }

    @Test func ticksConvertUsingMachTimebase() {
        var timebase = mach_timebase_info_data_t()
        _ = mach_timebase_info(&timebase)
        let ticks: UInt64 = 24_000_000
        let expected = UInt64((Double(ticks) * Double(timebase.numer) / Double(timebase.denom)).rounded(.down))
        let converted = BarProcess.ticksToNanoseconds(ticks)
        #expect(abs(Double(converted) - Double(expected)) < 4)
    }

    @Test func childActivityDetectsElapsedAndCPUDeltas() {
        let quiet = benchSample(cpuNanoseconds: 1, wallNanoseconds: 1)
        #expect(!BarProcess.childActivity(previous: quiet, current: quiet))
        let spawned = benchSample(cpuNanoseconds: 2, wallNanoseconds: 2, childElapsedTicks: 2_500_000)
        #expect(BarProcess.childActivity(previous: quiet, current: spawned))
        let cpuSpent = benchSample(cpuNanoseconds: 2, wallNanoseconds: 2, childCPUNanoseconds: 50_000)
        #expect(BarProcess.childActivity(previous: quiet, current: cpuSpent))
    }

    @Test func summaryFlagsWholeWindowCPUAndSpawns() {
        let stats = BenchCommand.Statistics(min: 8, avg: 8, max: 8)
        let okay = BenchCommand.Summary(
            memoryMB: stats, cpuAvgPercent: 0.05, cpuMaxPercent: 0.3,
            cpuTimeSeconds: 0.03, wallTimeSeconds: 60, childSpawns: 0,
            checksSpawns: true, seconds: 60, memorySamples: 61, cpuSamples: 60
        )
        #expect(okay.withinBudget)
        let overCPU = BenchCommand.Summary(
            memoryMB: stats, cpuAvgPercent: 0.2, cpuMaxPercent: 0.5,
            cpuTimeSeconds: 0.12, wallTimeSeconds: 60, childSpawns: 0,
            checksSpawns: true, seconds: 60, memorySamples: 61, cpuSamples: 60
        )
        #expect(!overCPU.withinBudget)
        #expect(overCPU.violations.contains { $0.contains("cpu avg") })
        let spawns = BenchCommand.Summary(
            memoryMB: stats, cpuAvgPercent: 0.01, cpuMaxPercent: 0.1,
            cpuTimeSeconds: 0.006, wallTimeSeconds: 60, childSpawns: 2,
            checksSpawns: true, seconds: 60, memorySamples: 61, cpuSamples: 60
        )
        #expect(spawns.violations.contains { $0.contains("child spawns") })
        let unchecked = BenchCommand.Summary(
            memoryMB: stats, cpuAvgPercent: 0.01, cpuMaxPercent: 0.1,
            cpuTimeSeconds: 0.006, wallTimeSeconds: 60, childSpawns: 2,
            checksSpawns: false, seconds: 60, memorySamples: 61, cpuSamples: 60
        )
        #expect(unchecked.withinBudget)
    }

    @Test func buildVersionIsAlwaysPrintable() {
        #expect(!BuildVersion.display.isEmpty)
        #expect(BuildVersion.line.hasPrefix("rebar "))
    }
}

@Test func loginItemUsesTheHomebrewLinkThatSurvivesUpgrades() {
    let cellar = "/opt/homebrew/Cellar/rebar/0.2.0/bin/rebar"
    let link = "/opt/homebrew/opt/rebar/bin/rebar"
    #expect(ServiceCommand.stablePath(cellar, exists: { $0 == link }) == link)
    #expect(ServiceCommand.stablePath(cellar, exists: { _ in false }) == cellar)
    #expect(ServiceCommand.stablePath("/Users/me/rebar/.build/release/rebar", exists: { _ in true })
        == "/Users/me/rebar/.build/release/rebar")
}
