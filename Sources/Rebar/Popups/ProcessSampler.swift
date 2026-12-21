import Darwin
import Foundation

/// In-process process sampling for the CPU and RAM popups (SPEC §14.5).
/// No process spawns: only `proc_listallpids`, `proc_pidinfo` and `proc_pid_rusage`.
@MainActor
final class ProcessSampler {
    struct CPUSample: Sendable, Equatable {
        var usages: [ProcessUsage]
        var isWarm: Bool
    }

    private var previousTicks: [pid_t: UInt64] = [:]
    private var previousTime: Date?
    private var hasBaseline = false
    private let limit = 5

    /// Per-process CPU percentages from `proc_taskinfo` deltas. The first call only
    /// records the baseline and returns `isWarm == false`.
    func sampleCPU(now: Date) -> CPUSample {
        let current = currentCPUTicks()
        let elapsed = previousTime.map { now.timeIntervalSince($0) } ?? 0
        guard hasBaseline, elapsed > 0 else {
            previousTicks = current
            previousTime = now
            hasBaseline = true
            return CPUSample(usages: [], isWarm: false)
        }
        var values: [(pid: pid_t, value: Double)] = []
        let nanoseconds = elapsed * 1_000_000_000
        for (pid, total) in current {
            guard let previous = previousTicks[pid] else { continue }
            // `pti_total_*` are Mach ticks, not nanoseconds (125/3 ns each on Apple Silicon).
            let delta = BarProcess.ticksToNanoseconds(total &- previous)
            let percent = Double(delta) / nanoseconds * 100
            if percent.isFinite, percent > 0 {
                values.append((pid, percent))
            }
        }
        previousTicks = current
        previousTime = now
        return CPUSample(usages: top(values), isWarm: true)
    }

    /// Top processes by physical footprint (`ri_phys_footprint`), in bytes.
    func sampleFootprint() -> [ProcessUsage] {
        var values: [(pid: pid_t, value: Double)] = []
        for pid in listPIDs() where pid > 0 {
            var info = rusage_info_v2()
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, rebound)
                }
            }
            guard result == 0 else { continue }
            let footprint = info.ri_phys_footprint
            if footprint > 0 {
                values.append((pid, Double(footprint)))
            }
        }
        return top(values)
    }

    // MARK: - libproc helpers

    private func currentCPUTicks() -> [pid_t: UInt64] {
        var ticks: [pid_t: UInt64] = [:]
        let pids = listPIDs()
        ticks.reserveCapacity(pids.count)
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        for pid in pids where pid > 0 {
            var info = proc_taskinfo()
            let result = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size)
            guard result == size else { continue }
            ticks[pid] = info.pti_total_user &+ info.pti_total_system
        }
        return ticks
    }

    private func listPIDs() -> [pid_t] {
        let estimate = proc_listallpids(nil, 0)
        let capacity = max(Int(estimate) + 32, 64)
        var pids = [pid_t](repeating: 0, count: capacity)
        let count = proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.size))
        guard count > 0 else { return [] }
        return Array(pids.prefix(min(Int(count), capacity)))
    }

    private func top(_ values: [(pid: pid_t, value: Double)]) -> [ProcessUsage] {
        values
            .sorted { $0.value > $1.value }
            .prefix(limit)
            .map { ProcessUsage(pid: $0.pid, name: processName($0.pid), value: $0.value) }
    }

    private func processName(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 64)
        if proc_name(pid, &buffer, UInt32(buffer.count)) > 0 {
            return decode(buffer)
        }
        var path = [CChar](repeating: 0, count: 1024)
        if proc_pidpath(pid, &path, UInt32(path.count)) > 0 {
            return URL(fileURLWithPath: decode(path)).lastPathComponent
        }
        return "PID \(pid)"
    }

    private func decode(_ buffer: [CChar]) -> String {
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
