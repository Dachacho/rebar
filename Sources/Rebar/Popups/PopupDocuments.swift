import Foundation

/// Pure document builders for the CPU, RAM and battery popups (SPEC §14.5).
enum PopupDocuments {
    static let defaultWidth: Double = 280
    private static let topProcessLimit = 5
    private static let maxProcessName = 18

    // MARK: - CPU

    /// Process names say what you are running, so privacy mode leaves them out.
    static func cpu(_ detail: CpuDetail, privacy: Bool = false) -> PopupDocument {
        let busy = detail.userPercent.flatMap { user in detail.systemPercent.map { user + $0 } }
        let header = PopupHeader(
            title: "CPU", value: percent(busy, decimals: 0), detail: "in use",
            segments: [
                .init(fraction: (detail.userPercent ?? 0) / 100, role: .accent),
                .init(fraction: (detail.systemPercent ?? 0) / 100, role: .faint),
            ]
        )
        let usage = PopupSection(rows: [
            PopupRow(label: "User", value: percent(detail.userPercent, decimals: 1), swatch: .accent),
            PopupRow(label: "System", value: percent(detail.systemPercent, decimals: 1), swatch: .faint),
            PopupRow(label: "Load", value: [detail.load1, detail.load5, detail.load15]
                .map { fixed($0, decimals: 2) }.joined(separator: "  ")),
            PopupRow(label: "Thermal", value: detail.thermal.label, valueRole: detail.thermal.role),
        ])
        let processes = PopupSection(title: "Top processes", rows: processRows(detail.topProcesses, warmingUp: detail.warmingUp) { usage in
            percent(usage.value, decimals: 1)
        })
        return PopupDocument(
            width: defaultWidth, header: header, sections: privacy ? [usage] : [usage, processes],
            footer: PopupFooter(title: "Activity Monitor", action: .openActivityMonitor)
        )
    }

    // MARK: - RAM

    static func ram(_ detail: RamDetail, privacy: Bool = false) -> PopupDocument {
        let total = Double(max(detail.totalBytes, 1))
        let used = Double(detail.usedBytes) / total
        let compressed = min(Double(detail.compressedBytes) / total, used)
        let swap = detail.swapTotalBytes == 0
            ? "Off"
            : "\(formatBytes(detail.swapUsedBytes)) of \(formatBytes(detail.swapTotalBytes))"
        let header = PopupHeader(
            title: "Memory", value: "\(fixed(used * 100, decimals: 0))%",
            detail: "\(formatBytes(detail.usedBytes)) of \(formatBytes(detail.totalBytes))",
            segments: [
                .init(fraction: used - compressed, role: .accent),
                .init(fraction: compressed, role: .faint),
            ]
        )
        let memory = PopupSection(rows: [
            PopupRow(label: "Apps and system", value: formatBytes(detail.usedBytes - min(detail.compressedBytes, detail.usedBytes)), swatch: .accent),
            PopupRow(label: "Compressed", value: formatBytes(detail.compressedBytes), swatch: .faint),
            PopupRow(label: "Swap", value: swap),
            PopupRow(label: "Pressure", value: detail.pressure.label, valueRole: detail.pressure.role),
        ])
        let processes = PopupSection(title: "Top processes", rows: processRows(detail.topProcesses, warmingUp: false) { usage in
            formatBytes(UInt64(max(0, usage.value)))
        })
        return PopupDocument(
            width: defaultWidth, header: header, sections: privacy ? [memory] : [memory, processes],
            footer: PopupFooter(title: "Activity Monitor", action: .openActivityMonitor)
        )
    }

    // MARK: - Battery

    static func battery(_ detail: BatteryDetail) -> PopupDocument {
        let role = batteryPercentRole(detail)
        let header = PopupHeader(
            title: "Battery", value: "\(Int(detail.percent.rounded()))%", valueRole: role,
            detail: detail.state.label,
            segments: [.init(
                fraction: detail.percent / 100,
                role: detail.state == .charging ? .success : (role == .text ? .accent : role)
            )]
        )
        let rows = PopupSection(rows: [
            PopupRow(label: detail.state == .charging ? "Time to full" : "Time remaining", value: detail.timeRemaining ?? "—"),
            PopupRow(label: "Power source", value: detail.powerSource),
        ])
        let health = PopupSection(title: "Health", rows: [
            PopupRow(label: "Cycle count", value: detail.cycleCount.map(String.init) ?? "—"),
            PopupRow(label: "Condition", value: detail.condition ?? "—"),
        ])
        return PopupDocument(width: defaultWidth, header: header, sections: [rows, health])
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
        let largest = top.map(\.value).max() ?? 0
        return top.map { item in
            PopupRow(
                label: ModuleSupport.truncate(item.name, maxChars: maxProcessName), value: value(item), labelRole: .text,
                fraction: largest > 0 ? max(0, item.value) / largest : 0
            )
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
