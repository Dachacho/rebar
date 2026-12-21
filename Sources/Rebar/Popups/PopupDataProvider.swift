import Darwin
import Foundation

/// Live CPU and RAM detail for popups, sampled only while a popup is open.
@MainActor
final class PopupDataProvider {
    private let processes = ProcessSampler()
    private var previousHostTicks: [UInt32]?

    // MARK: - CPU

    func cpuDetail(now: Date) -> CpuDetail {
        let usage = sampleHostUsage()
        let processSample = processes.sampleCPU(now: now)
        let load = loadAverages()
        return CpuDetail(
            userPercent: usage?.user,
            systemPercent: usage?.system,
            idlePercent: usage?.idle,
            load1: load.0,
            load5: load.1,
            load15: load.2,
            thermal: thermalLevel(),
            topProcesses: processSample.usages,
            warmingUp: !processSample.isWarm
        )
    }

    /// Aggregates `host_processor_info` deltas into user (incl. nice), system and idle.
    private func sampleHostUsage() -> (user: Double, system: Double, idle: Double)? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let status = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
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
        defer { previousHostTicks = current }
        guard let previous = previousHostTicks, previous.count == current.count else { return nil }

        let userState = Int(CPU_STATE_USER)
        let niceState = Int(CPU_STATE_NICE)
        let systemState = Int(CPU_STATE_SYSTEM)
        let idleState = Int(CPU_STATE_IDLE)
        var user: UInt64 = 0
        var system: UInt64 = 0
        var idle: UInt64 = 0
        for index in 0..<tickCount {
            let delta = UInt64(current[index] &- previous[index])
            switch index % states {
            case userState, niceState: user &+= delta
            case systemState: system &+= delta
            case idleState: idle &+= delta
            default: break
            }
        }
        let total = user &+ system &+ idle
        guard total > 0 else { return (0, 0, 100) }
        let divisor = Double(total)
        return (Double(user) / divisor * 100, Double(system) / divisor * 100, Double(idle) / divisor * 100)
    }

    private func loadAverages() -> (Double, Double, Double) {
        var loads = [Double](repeating: 0, count: 3)
        let count = getloadavg(&loads, 3)
        guard count == 3 else { return (0, 0, 0) }
        return (loads[0], loads[1], loads[2])
    }

    private func thermalLevel() -> ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .nominal
        }
    }

    // MARK: - RAM

    func ramDetail() -> RamDetail {
        let memory = memoryStats()
        return RamDetail(
            usedBytes: memory.usedBytes,
            totalBytes: memory.totalBytes,
            compressedBytes: memory.compressedBytes,
            swapUsedBytes: memory.swapUsedBytes,
            swapTotalBytes: memory.swapTotalBytes,
            pressure: memoryPressure(usedBytes: memory.usedBytes, totalBytes: memory.totalBytes),
            topProcesses: processes.sampleFootprint()
        )
    }

    private func memoryStats() -> (usedBytes: UInt64, totalBytes: UInt64, compressedBytes: UInt64, swapUsedBytes: UInt64, swapTotalBytes: UInt64) {
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        let pageSize = UInt64(getpagesize())
        var usedBytes: UInt64 = 0
        var compressedBytes: UInt64 = 0

        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let status = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPointer, &count)
            }
        }
        if status == KERN_SUCCESS, pageSize > 0 {
            let usedPages = UInt64(stats.active_count) &+ UInt64(stats.wire_count) &+ UInt64(stats.compressor_page_count)
            usedBytes = min(totalBytes, usedPages &* pageSize)
            compressedBytes = UInt64(stats.compressor_page_count) &* pageSize
        }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        let swapOK = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0
        let swapUsedBytes = swapOK ? UInt64(swap.xsu_used) : 0
        let swapTotalBytes = swapOK ? UInt64(swap.xsu_total) : 0
        return (usedBytes, totalBytes, compressedBytes, swapUsedBytes, swapTotalBytes)
    }

    private func memoryPressure(usedBytes: UInt64, totalBytes: UInt64) -> MemoryPressureLevel {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            switch level {
            case 1: return .normal
            case 2: return .warning
            default: return level >= 3 ? .critical : .normal
            }
        }
        guard totalBytes > 0 else { return .normal }
        let percent = Double(usedBytes) / Double(totalBytes) * 100
        if percent >= 85 { return .critical }
        if percent >= 70 { return .warning }
        return .normal
    }
}
