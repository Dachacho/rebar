import Darwin
import Foundation

/// Reads the running bar's pidfile and samples its resource usage via `proc_pid_rusage`.
enum BarProcess {
    struct Sample: Sendable, Equatable {
        var physFootprintBytes: UInt64
        var cpuTimeNanoseconds: UInt64
        var wallTimeNanoseconds: UInt64

        /// 1 MB = 1,000,000 bytes (matches `footprint` and the SPEC §10 budget unit).
        var memoryMB: Double {
            Double(physFootprintBytes) / CLIConstants.bytesPerMB
        }
    }

    /// Reads `RebarPaths.pidFileURL` and returns the pid only when that process is alive.
    static func runningPID() -> pid_t? {
        guard let text = try? String(contentsOf: RebarPaths.pidFileURL, encoding: .utf8) else {
            return nil
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pid = Int32(trimmed), pid > 0 else { return nil }
        guard isAlive(pid) else { return nil }
        return pid
    }

    static func isAlive(_ pid: pid_t) -> Bool {
        kill(pid, 0) == 0
    }

    /// Samples one pid. Returns nil when the process is gone or cannot be sampled.
    static func sample(_ pid: pid_t) -> Sample? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
                proc_pid_rusage(pid, RUSAGE_INFO_V4, rebound)
            }
        }
        guard result == 0 else { return nil }
        let ticks = info.ri_user_time &+ info.ri_system_time
        return Sample(
            physFootprintBytes: info.ri_phys_footprint,
            cpuTimeNanoseconds: ticksToNanoseconds(ticks),
            wallTimeNanoseconds: clock_gettime_nsec_np(CLOCK_MONOTONIC)
        )
    }

    /// `proc_pid_rusage` reports `ri_user_time` / `ri_system_time` in Mach absolute-time ticks,
    /// not nanoseconds. On Intel the timebase is 1:1 so ticks == ns; on Apple Silicon it is
    /// 125/3 (24 MHz), so treating the raw values as ns under-reports CPU by ~41.7x.
    /// Verified on macOS 15 arm64: raw deltas match `mach_absolute_time()` and, scaled by
    /// `mach_timebase_info`, match `getrusage(RUSAGE_SELF)`.
    static func ticksToNanoseconds(_ ticks: UInt64) -> UInt64 {
        let timebase = machTimebase
        if timebase.numer == timebase.denom { return ticks }
        let product = ticks.multipliedFullWidth(by: timebase.numer)
        return timebase.denom.dividingFullWidth(product).quotient
    }

    private struct MachTimebase: Sendable {
        var numer: UInt64
        var denom: UInt64
    }

    private static let machTimebase: MachTimebase = {
        var info = mach_timebase_info_data_t()
        let status = mach_timebase_info(&info)
        guard status == KERN_SUCCESS, info.numer != 0, info.denom != 0 else {
            return MachTimebase(numer: 1, denom: 1)
        }
        return MachTimebase(numer: UInt64(info.numer), denom: UInt64(info.denom))
    }()

    /// CPU% over the interval between two samples: deltaCPU / deltaWall * 100.
    static func cpuPercent(previous: Sample, current: Sample) -> Double {
        let cpuDelta = current.cpuTimeNanoseconds >= previous.cpuTimeNanoseconds
            ? current.cpuTimeNanoseconds - previous.cpuTimeNanoseconds
            : 0
        let wallDelta = current.wallTimeNanoseconds > previous.wallTimeNanoseconds
            ? current.wallTimeNanoseconds - previous.wallTimeNanoseconds
            : 0
        guard wallDelta > 0 else { return 0 }
        return Double(cpuDelta) / Double(wallDelta) * 100.0
    }
}
