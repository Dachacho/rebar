import Foundation

// MARK: - Popup identifiers and semantic roles

enum PopupKind: String, Sendable, Equatable {
    case clock
    case cpu
    case ram
    case battery
}

/// Named theme roles resolved by the popup painter. Keeping roles (not raw colors)
/// here lets the document builders stay pure and testable.
enum PopupColorRole: Sendable, Equatable {
    case text
    case muted
    case faint
    case accentText
    /// Filled accent (today, a meter) and the ink on it.
    case accent
    case onAccent
    case pillBgSelected
    case track
    case separator
    case warning
    case danger
    case success
}

struct PopupRow: Sendable, Equatable {
    var label: String
    var value: String
    var labelRole: PopupColorRole = .muted
    var valueRole: PopupColorRole = .text
    /// Share of the largest row (0–1), drawn as a small bar before the value.
    var fraction: Double?
    /// Colour key dot before the label, matching a header meter segment.
    var swatch: PopupColorRole?

    init(
        label: String, value: String, labelRole: PopupColorRole = .muted, valueRole: PopupColorRole = .text,
        fraction: Double? = nil, swatch: PopupColorRole? = nil
    ) {
        self.label = label
        self.value = value
        self.labelRole = labelRole
        self.valueRole = valueRole
        self.fraction = fraction
        self.swatch = swatch
    }
}

/// The answer first: a quiet title, one big number with its context, and a meter.
struct PopupHeader: Sendable, Equatable {
    struct Segment: Sendable, Equatable {
        var fraction: Double
        var role: PopupColorRole
    }

    var title: String
    var value: String
    var valueRole: PopupColorRole = .text
    var detail: String
    var segments: [Segment]
}

struct PopupSection: Sendable, Equatable {
    var title: String?
    var rows: [PopupRow]

    init(title: String? = nil, rows: [PopupRow]) {
        self.title = title
        self.rows = rows
    }
}

enum PopupAction: Sendable, Equatable {
    case calendarPrevious
    case calendarNext
    case calendarToday
    case openActivityMonitor
}

struct PopupFooter: Sendable, Equatable {
    var title: String
    var action: PopupAction
}

struct CalendarDayModel: Sendable, Equatable {
    var day: Int
    var isToday: Bool
    var isWeekend: Bool = false
}

struct CalendarMonthModel: Sendable, Equatable {
    var year: Int
    var month: Int
    var title: String
    /// Seven short weekday names already rotated to the configured first weekday.
    var weekdaySymbols: [String]
    /// Six rows of seven cells; nil cells pad the start/end of the month.
    var weeks: [[CalendarDayModel?]]
}

struct PopupDocument: Sendable, Equatable {
    var width: Double
    var header: PopupHeader?
    var sections: [PopupSection]
    var calendar: CalendarMonthModel?
    var footer: PopupFooter?

    init(width: Double = PopupMetrics.defaultWidth, header: PopupHeader? = nil, sections: [PopupSection] = [], calendar: CalendarMonthModel? = nil, footer: PopupFooter? = nil) {
        self.width = width
        self.header = header
        self.sections = sections
        self.calendar = calendar
        self.footer = footer
    }
}

// MARK: - Popup values sampled while a popup is open

enum ThermalLevel: Sendable, Equatable {
    case nominal
    case fair
    case serious
    case critical

    var label: String {
        switch self {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        }
    }

    var role: PopupColorRole {
        switch self {
        case .nominal, .fair: return .text
        case .serious: return .warning
        case .critical: return .danger
        }
    }
}

struct ProcessUsage: Sendable, Equatable {
    var pid: Int32
    var name: String
    /// CPU percent for CPU rows, footprint bytes for RAM rows.
    var value: Double
}

struct CpuDetail: Sendable, Equatable {
    var userPercent: Double?
    var systemPercent: Double?
    var idlePercent: Double?
    var load1: Double
    var load5: Double
    var load15: Double
    var thermal: ThermalLevel
    var topProcesses: [ProcessUsage]
    var warmingUp: Bool = false
}

enum MemoryPressureLevel: Sendable, Equatable {
    case normal
    case warning
    case critical

    var label: String {
        switch self {
        case .normal: return "Normal"
        case .warning: return "Warning"
        case .critical: return "Critical"
        }
    }

    var role: PopupColorRole {
        switch self {
        case .normal: return .text
        case .warning: return .warning
        case .critical: return .danger
        }
    }
}

struct RamDetail: Sendable, Equatable {
    var usedBytes: UInt64
    var totalBytes: UInt64
    var compressedBytes: UInt64
    var swapUsedBytes: UInt64
    var swapTotalBytes: UInt64
    var pressure: MemoryPressureLevel
    var topProcesses: [ProcessUsage]
}

enum BatteryState: Sendable, Equatable {
    case charging
    case onBattery
    case full

    var label: String {
        switch self {
        case .charging: return "Charging"
        case .onBattery: return "On battery"
        case .full: return "Full"
        }
    }
}

struct BatteryDetail: Sendable, Equatable {
    var percent: Double
    var state: BatteryState
    var timeRemaining: String?
    var powerSource: String
    var cycleCount: Int?
    var condition: String?
    var lowThreshold: Double
    var criticalThreshold: Double
}
