import CoreGraphics
import Foundation
import Testing
@testable import Rebar

@Test func cpuPopupDocumentRowsSectionsAndFooter() {
    let detail = CpuDetail(
        userPercent: 12.5,
        systemPercent: 3.2,
        idlePercent: 84.3,
        load1: 1.5,
        load5: 2.25,
        load15: 3.0,
        thermal: .fair,
        topProcesses: [
            ProcessUsage(pid: 1, name: "WindowServer", value: 12.3),
            ProcessUsage(pid: 2, name: "kernel_task", value: 8.1),
            ProcessUsage(pid: 3, name: "Safari", value: 4.4),
            ProcessUsage(pid: 4, name: "Terminal", value: 2.0),
            ProcessUsage(pid: 5, name: "Xcode", value: 1.1),
            ProcessUsage(pid: 6, name: "Sixth", value: 0.9),
        ],
        warmingUp: false
    )
    let document = PopupDocuments.cpu(detail)
    #expect(document.sections.map(\.title) == [nil, "Top processes"])
    #expect(document.sections[0].rows.map(\.label) == ["User", "System", "Load", "Thermal"])
    #expect(document.sections[0].rows.map(\.value) == ["12.5%", "3.2%", "1.50  2.25  3.00", "Fair"])
    #expect(document.header?.value == "16%")
    #expect(document.sections[1].rows.first?.fraction == 1)
    #expect(document.sections[1].rows.count == 5)
    #expect(document.sections[1].rows.first?.label == "WindowServer")
    #expect(document.sections[1].rows.first?.value == "12.3%")
    #expect(document.footer == PopupFooter(title: "Activity Monitor", action: .openActivityMonitor))

    let warming = CpuDetail(
        userPercent: nil, systemPercent: nil, idlePercent: nil,
        load1: 0, load5: 0, load15: 0, thermal: .nominal,
        topProcesses: [], warmingUp: true
    )
    let warmingDoc = PopupDocuments.cpu(warming)
    #expect(warmingDoc.sections[0].rows.prefix(2).map(\.value) == ["—", "—"])
    #expect(warmingDoc.sections[1].rows.first?.label == "Sampling…")
}

@Test func ramPopupDocumentFormattingAndPressureRoles() {
    let detail = RamDetail(
        usedBytes: 12 * 1024 * 1024 * 1024,
        totalBytes: 16 * 1024 * 1024 * 1024,
        compressedBytes: 1536 * 1024 * 1024,
        swapUsedBytes: 512 * 1024 * 1024,
        swapTotalBytes: 2 * 1024 * 1024 * 1024,
        pressure: .warning,
        topProcesses: [
            ProcessUsage(pid: 10, name: "Safari", value: 2.5 * 1024 * 1024 * 1024),
            ProcessUsage(pid: 11, name: "Xcode", value: 1024 * 1024 * 1024),
        ]
    )
    let document = PopupDocuments.ram(detail)
    #expect(document.sections.map(\.title) == [nil, "Top processes"])
    #expect(document.sections[0].rows.map(\.label) == ["Apps and system", "Compressed", "Swap", "Pressure"])
    #expect(document.header?.value == "75%")
    #expect(document.header?.detail == "12.0 GB of 16.0 GB")
    #expect(document.sections[0].rows[0].value == "10.5 GB")
    #expect(document.sections[0].rows[1].value == "1.5 GB")
    #expect(document.sections[0].rows[2].value == "512.0 MB of 2.0 GB")
    #expect(document.sections[0].rows[3].value == "Warning")
    #expect(document.sections[0].rows[3].valueRole == .warning)
    #expect(document.sections[1].rows.first?.value == "2.5 GB")
    #expect(document.footer?.action == .openActivityMonitor)

    #expect(PopupDocuments.formatBytes(0) == "0 B")
    #expect(PopupDocuments.formatBytes(1023) == "1023 B")
    #expect(PopupDocuments.formatBytes(1024) == "1.0 KB")
    #expect(PopupDocuments.formatBytes(1024 * 1024) == "1.0 MB")

    var noSwap = detail
    noSwap.swapUsedBytes = 0
    noSwap.swapTotalBytes = 0
    noSwap.pressure = .critical
    let noSwapDoc = PopupDocuments.ram(noSwap)
    #expect(noSwapDoc.sections[0].rows[2].value == "Off")
    #expect(noSwapDoc.sections[0].rows[3].valueRole == .danger)
}

@Test func batteryPopupDocumentAndThresholdRoles() {
    var detail = BatteryDetail(
        percent: 55,
        state: .onBattery,
        timeRemaining: "2 h 15 m",
        powerSource: "Battery",
        cycleCount: 328,
        condition: "Normal",
        lowThreshold: 20,
        criticalThreshold: 10
    )
    let normal = PopupDocuments.battery(detail)
    #expect(normal.sections.map(\.title) == [nil, "Health"])
    #expect(normal.sections[0].rows.map(\.label) == ["Time remaining", "Power source"])
    #expect(normal.sections[0].rows.map(\.value) == ["2 h 15 m", "Battery"])
    #expect(normal.header?.value == "55%")
    #expect(normal.header?.detail == "On battery")
    #expect(normal.header?.valueRole == .text)
    #expect(normal.sections[1].rows.map(\.value) == ["328", "Normal"])

    detail.percent = 15
    #expect(PopupDocuments.batteryPercentRole(detail) == .warning)
    detail.percent = 9
    #expect(PopupDocuments.batteryPercentRole(detail) == .danger)
    detail.percent = 5
    detail.state = .charging
    #expect(PopupDocuments.batteryPercentRole(detail) == .text)
    #expect(PopupDocuments.battery(detail).header?.detail == "Charging")
    detail.state = .full
    #expect(PopupDocuments.battery(detail).header?.detail == "Full")
    detail.state = .onBattery
    detail.timeRemaining = nil
    detail.cycleCount = nil
    detail.condition = nil
    let missing = PopupDocuments.battery(detail)
    #expect(missing.sections[0].rows[0].value == "—")
    #expect(missing.sections[1].rows.map(\.value) == ["—", "—"])
}

@Test func popupFormattingHelpers() {
    #expect(PopupDocuments.formatMinutes(0) == "0 m")
    #expect(PopupDocuments.formatMinutes(42) == "42 m")
    #expect(PopupDocuments.formatMinutes(60) == "1 h")
    #expect(PopupDocuments.formatMinutes(65) == "1 h 5 m")
    #expect(PopupDocuments.formatMinutes(-1) == nil)
    #expect(PopupDocuments.percent(nil, decimals: 1) == "—")
    #expect(PopupDocuments.percent(12.34, decimals: 1) == "12.3%")
    #expect(BatteryDetailSource.formatDuration(seconds: 3600) == "1 h")
    #expect(BatteryDetailSource.formatDuration(seconds: 120) == "2 m")
}

@Test @MainActor
func popupLayoutCalendarHeightHitsAndTodayCapsule() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US_POSIX")
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 2
    let today = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21))!
    let document = CalendarPopup.document(month: today, today: today, calendar: calendar)
    let resolved = Config().resolve()
    let layout = PopupLayoutEngine.layout(
        document: document,
        tokens: resolved.theme.tokens,
        appearance: .dark,
        barFont: resolved.bar.font,
        text: TextRenderer()
    )
    let expectedHeight: Double = PopupMetrics.padding * 2
        + PopupMetrics.calendarHeaderHeight
        + PopupMetrics.weekdayHeight
        + Double(CalendarPopup.weekCount) * PopupMetrics.calendarRowHeight
    #expect(abs(Double(layout.size.width) - CalendarPopup.calendarWidth) < 0.001)
    #expect(abs(Double(layout.size.height) - expectedHeight) < 0.001)
    #expect(layout.hitRegions.contains { $0.action == .calendarPrevious })
    #expect(layout.hitRegions.contains { $0.action == .calendarNext })
    #expect(layout.hitRegions.contains { $0.action == .calendarToday })
    let capsules = layout.drawOps.filter { op in
        if case .capsule = op { return true }
        return false
    }
    #expect(capsules.count == 1)
    let texts = layout.drawOps.compactMap { op -> String? in
        if case .text(let string, _, _, _, _) = op { return string }
        return nil
    }
    #expect(texts.contains("21"))
    #expect(texts.contains("Mon"))
}

@Test @MainActor
func popupDataProviderSamplesInProcess() {
    let provider = PopupDataProvider()
    let ram = provider.ramDetail()
    #expect(ram.totalBytes > 0)
    #expect(ram.usedBytes <= ram.totalBytes)
    #expect(ram.topProcesses.count <= 5)

    let first = provider.cpuDetail(now: Date())
    #expect(first.warmingUp)
    #expect(first.userPercent == nil)
    #expect(first.load15 >= 0)
    let second = provider.cpuDetail(now: Date().addingTimeInterval(0.2))
    #expect(!second.warmingUp)
    #expect(second.topProcesses.count <= 5)
}

@Test @MainActor
func popupLayoutFooterHitRegionMatchesDocument() {
    let detail = CpuDetail(
        userPercent: 1, systemPercent: 2, idlePercent: 97,
        load1: 0.5, load5: 0.4, load15: 0.3, thermal: .nominal,
        topProcesses: [], warmingUp: false
    )
    let document = PopupDocuments.cpu(detail)
    let resolved = Config().resolve()
    let layout = PopupLayoutEngine.layout(
        document: document,
        tokens: resolved.theme.tokens,
        appearance: .light,
        barFont: resolved.bar.font,
        text: TextRenderer()
    )
    #expect(layout.hitRegions.contains { $0.action == .openActivityMonitor })
    #expect(layout.size.height > 2 * 12)
}
