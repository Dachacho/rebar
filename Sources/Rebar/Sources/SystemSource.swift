import Darwin
import Foundation

/// CPU and RAM usage sampled in-process from Mach host statistics.
/// No timers live here: the shared ticker calls `sample()`.
@MainActor
final class SystemSource {
    private var previousCPUTicks: [UInt32]?

    init() {}

    func sample() -> SystemSample {
        SystemSample(cpuPercent: sampleCPU(), ramPercent: sampleRAM())
    }

    // MARK: - CPU

    /// `host_processor_info` tick counters for every CPU; deltas between calls
    /// give the busy percentage. The first call returns nil.
    private func sampleCPU() -> Double? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let status = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &info,
            &infoCount
        )
        guard status == KERN_SUCCESS, let info else { return nil }
        defer {
            _ = vm_deallocate(
                mach_task_self_,
                vm_address_t(bitPattern: info),
                vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            )
        }

        let states = Int(CPU_STATE_MAX)
        let tickCount = Int(cpuCount) * states
        guard states > 0, tickCount > 0, Int(infoCount) >= tickCount else { return nil }

        var current = [UInt32](repeating: 0, count: tickCount)
        for index in 0..<tickCount {
            current[index] = UInt32(bitPattern: info[index])
        }
        defer { previousCPUTicks = current }

        guard let previousCPUTicks, previousCPUTicks.count == current.count else { return nil }

        let idleState = Int(CPU_STATE_IDLE)
        var busy: UInt64 = 0
        var total: UInt64 = 0
        for index in 0..<tickCount {
            // Tick counters are 32-bit and wrap; wrapping subtraction preserves the delta.
            let delta = UInt64(current[index] &- previousCPUTicks[index])
            total &+= delta
            if index % states != idleState {
                busy &+= delta
            }
        }
        guard total > 0 else { return 0 }
        let percent = Double(busy) / Double(total) * 100
        return min(100, max(0, percent))
    }

    // MARK: - RAM

    private func sampleRAM() -> Double? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let status = withUnsafeMutablePointer(to: &stats) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPointer, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }

        let pageSize = UInt64(getpagesize())
        guard pageSize > 0 else { return nil }
        let totalPages = ProcessInfo.processInfo.physicalMemory / pageSize
        guard totalPages > 0 else { return nil }

        let usedPages = UInt64(stats.active_count)
            + UInt64(stats.wire_count)
            + UInt64(stats.compressor_page_count)
        let percent = Double(usedPages) / Double(totalPages) * 100
        return min(100, max(0, percent))
    }
}
