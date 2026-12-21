import Foundation

/// Pure document builders for the CPU, RAM and battery popups (SPEC §14.5).
enum PopupDocuments {
    static let defaultWidth: Double = 280
    private static let topProcessLimit = 5
    private static let maxProcessName = 18

    // MARK: - CPU

    static func cpu(_ detail: CpuDetail) -> PopupDocument {
        let usage = PopupSection(title: "CPU", rows: [
            PopupRow(label: "User", value: percent(detail.userPercent, decimals: 1)),
            PopupRow(label: "System", value: percent(detail.systemPercent, decimals: 1)),
            PopupRow(label: "Idle", value: percent(detail.idlePercent, decimals: 1)),
        ])
        let load = PopupSection(title: "Load average", rows: [
            PopupRow(label: "1 min", value: fixed(detail.load1, decimals: 2)),
            PopupRow(label: "5 min", value: fixed(detail.load5, decimals: 2)),
            PopupRow(label: "15 min", value: fixed(detail.load15, decimals: 2)),
        ])
        let thermal = PopupSection(title: "Thermal", rows: [
            PopupRow(label: "State", value: detail.thermal.label),
        ])
        let processes = PopupSection(title: "Top processes", rows: processRows(detail.topProcesses, warmingUp: detail.warmingUp) { usage in
            percent(usage.value, decimals: 1)
        })
        return PopupDocument(
            width: defaultWidth,
            sections: [usage, load, thermal, processes],
            calendar: nil,
            footer: PopupFooter(title: "Activity Monitor", action: .openActivityMonitor)
        )
    }

    // MARK: - RAM

    static func ram(_ detail: RamDetail) -> PopupDocument {
        let usedPercent = detail.totalBytes > 0
            ? Double(detail.usedBytes) / Double(detail.totalBytes) * 100
            : 0
        let swap: String
        if detail.swapTotalBytes == 0 {
            swap = "Off"
        } else {
            swap = "\(formatBytes(detail.swapUsedBytes)) of \(formatBytes(detail.swapTotalBytes))"
        }
        let memory = PopupSection(title: "Memory", rows: [
            PopupRow(label: "Used", value: "\(formatBytes(detail.usedBytes)) (\(fixed(usedPercent, decimals: 0))%)"),
            PopupRow(label: "Compressed", value: formatBytes(detail.compressedBytes)),
            PopupRow(label: "Swap", value: swap),
            PopupRow(label: "Pressure", value: detail.pressure.label, valueRole: detail.pressure.role),
        ])
        let processes = PopupSection(title: "Top processes", rows: processRows(detail.topProcesses, warmingUp: false) { usage in
            formatBytes(UInt64(max(0, usage.value)))
        })
        return PopupDocument(width: defaultWidth, sections: [memory, processes], calendar: nil, footer: nil)
    }

    // MARK: - Battery

    static func battery(_ detail: BatteryDetail) -> PopupDocument {
        let role = batteryPercentRole(detail)
        let battery = PopupSection(title: "Battery", rows: [
            PopupRow(label: "Percent", value: "\(Int(detail.percent.rounded()))%", valueRole: role),
            PopupRow(label: "State", value: detail.state.label),
            PopupRow(label: "Time remaining", value: detail.timeRemaining ?? "—"),
            PopupRow(label: "Power source", value: detail.powerSource),
        ])
        let health = PopupSection(title: "Health", rows: [
            PopupRow(label: "Cycle count", value: detail.cycleCount.map(String.init) ?? "—"),
            PopupRow(label: "Condition", value: detail.condition ?? "—"),
        ])
        return PopupDocument(width: defaultWidth, sections: [battery, health], calendar: nil, footer: nil)
    }

    /// `danger` below `critical_threshold`, `warning` below `low_threshold`; charging
    /// suppresses both, matching the battery module.
    static func batteryPercentRole(_ detail: BatteryDetail) -> PopupColorRole {
        guard detail.state != .charging else { return .text }
        if detail.percent < detail.criticalThreshold { return .danger }
        if detail.percent < detail.lowThreshold { return .warning }
        return .text
    }

    // MARK: - Formatting helpers

    private static func processRows(
        _ processes: [ProcessUsage],
        warmingUp: Bool,
        value: (ProcessUsage) -> String
    ) -> [PopupRow] {
        if warmingUp {
            return [PopupRow(label: "Sampling…", value: "—")]
        }
        let top = processes.prefix(topProcessLimit)
        if top.isEmpty {
            return [PopupRow(label: "None", value: "—")]
        }
        return top.map { item in
            PopupRow(label: ModuleSupport.truncate(item.name, maxChars: maxProcessName), value: value(item))
        }
    }

    static func percent(_ value: Double?, decimals: Int) -> String {
        guard let value, value.isFinite else { return "—" }
        return fixed(value, decimals: decimals) + "%"
    }

    static func fixed(_ value: Double, decimals: Int) -> String {
        guard value.isFinite else { return "—" }
        return String(format: "%.\(decimals)f", value)
    }

    /// Binary units with one decimal place, e.g. "1.5 GB"; deterministic across locales.
    static func formatBytes(_ bytes: UInt64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let units = ["KB", "MB", "GB", "TB"]
        var value = Double(bytes) / 1024
        var index = 0
        while value >= 1024, index < units.count - 1 {
            value /= 1024
            index += 1
        }
        return String(format: "%.1f %@", value, units[index])
    }

    /// Formats a positive duration in minutes as "1 h 5 m" / "42 m".
    static func formatMinutes(_ minutes: Int) -> String? {
        guard minutes >= 0 else { return nil }
        if minutes < 60 { return "\(minutes) m" }
        let hours = minutes / 60
        let remainder = minutes % 60
        return remainder == 0 ? "\(hours) h" : "\(hours) h \(remainder) m"
    }
}
