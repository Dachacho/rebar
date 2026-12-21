import CoreGraphics
import Foundation
import Testing
@testable import Rebar

private func testCalendar(firstWeekday: Int = 2) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US_POSIX")
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = firstWeekday
    return calendar
}

private func utcDate(_ year: Int, _ month: Int, _ day: Int, calendar: Calendar) -> Date {
    calendar.date(from: DateComponents(
        calendar: calendar,
        timeZone: calendar.timeZone,
        year: year,
        month: month,
        day: day
    ))!
}

@Test func calendarGridMondayFirstDecember2026() {
    let calendar = testCalendar(firstWeekday: 2)
    let today = utcDate(2026, 12, 21, calendar: calendar)
    let model = CalendarPopup.monthModel(containing: today, today: today, calendar: calendar)

    #expect(model.year == 2026)
    #expect(model.month == 12)
    #expect(model.weeks.count == 6)
    #expect(model.weeks.allSatisfy { $0.count == 7 })
    #expect(model.weekdaySymbols.count == 7)
    #expect(model.weekdaySymbols[0] == "Mon")
    #expect(model.title.contains("2026"))

    // 2026-12-01 is a Tuesday, so Monday-first leaves one leading empty cell.
    #expect(model.weeks[0][0] == nil)
    #expect(model.weeks[0][1]?.day == 1)
    #expect(model.weeks[0][2]?.day == 2)
    #expect(model.weeks[3][0]?.day == 21)
    #expect(model.weeks[3][0]?.isToday == true)
    let todayCells = model.weeks.flatMap { $0 }.compactMap { $0 }.filter(\.isToday)
    #expect(todayCells.count == 1)
    #expect(model.weeks[4][3]?.day == 31)
    #expect(model.weeks[5].allSatisfy { $0 == nil })
}

@Test func calendarGridSundayFirstRotatesWeekdays() {
    let calendar = testCalendar(firstWeekday: 1)
    let today = utcDate(2026, 12, 21, calendar: calendar)
    let model = CalendarPopup.monthModel(containing: today, today: today, calendar: calendar)

    #expect(model.weekdaySymbols[0] == "Sun")
    #expect(model.weekdaySymbols[1] == "Mon")
    // Tuesday is column 2 when the week starts on Sunday.
    #expect(model.weeks[0][0] == nil)
    #expect(model.weeks[0][1] == nil)
    #expect(model.weeks[0][2]?.day == 1)
}

@Test func calendarGridOnlyMarksTodayInDisplayedMonth() {
    let calendar = testCalendar(firstWeekday: 2)
    let today = utcDate(2026, 12, 21, calendar: calendar)
    let january = utcDate(2026, 1, 15, calendar: calendar)
    let model = CalendarPopup.monthModel(containing: january, today: today, calendar: calendar)
    let marked = model.weeks.flatMap { $0 }.compactMap { $0 }.filter(\.isToday)
    #expect(marked.isEmpty)
}

@Test func calendarGridHandlesLeapFebruary() {
    let calendar = testCalendar(firstWeekday: 2)
    let today = utcDate(2024, 2, 10, calendar: calendar)
    let model = CalendarPopup.monthModel(containing: today, today: today, calendar: calendar)
    let days = model.weeks.flatMap { $0 }.compactMap { $0 }
    #expect(days.count == 29)
    #expect(days.last?.day == 29)
}

@Test func calendarMonthNavigationAndWeekdaySetting() {
    let calendar = testCalendar(firstWeekday: 2)
    let december = utcDate(2026, 12, 21, calendar: calendar)
    let start = CalendarPopup.monthStart(containing: december, calendar: calendar)
    #expect(start == utcDate(2026, 12, 1, calendar: calendar))
    #expect(CalendarPopup.addingMonths(1, to: start, calendar: calendar) == utcDate(2027, 1, 1, calendar: calendar))
    #expect(CalendarPopup.addingMonths(-1, to: start, calendar: calendar) == utcDate(2026, 11, 1, calendar: calendar))

    #expect(CalendarPopup.firstWeekdayIndex(.locale) == nil)
    #expect(CalendarPopup.firstWeekdayIndex(.sunday) == 1)
    #expect(CalendarPopup.firstWeekdayIndex(.monday) == 2)
    #expect(CalendarPopup.firstWeekdayIndex(.saturday) == 7)

    let monday = CalendarPopup.calendar(
        firstWeekday: .monday,
        locale: Locale(identifier: "en_US_POSIX"),
        timeZone: TimeZone(identifier: "UTC")!
    )
    #expect(monday.firstWeekday == 2)
    let locale = CalendarPopup.calendar(
        firstWeekday: .locale,
        locale: Locale(identifier: "en_GB"),
        timeZone: TimeZone(identifier: "UTC")!
    )
    #expect(locale.firstWeekday == 2)
    let us = CalendarPopup.calendar(
        firstWeekday: .locale,
        locale: Locale(identifier: "en_US"),
        timeZone: TimeZone(identifier: "UTC")!
    )
    #expect(us.firstWeekday == 1)
}

@Test func popupGeometryCentersAndClamps() {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let bar = CGRect(x: 0, y: 872, width: 1440, height: 28)
    let size = CGSize(width: 280, height: 200)

    let centered = PopupGeometry.frame(
        size: size,
        anchor: PopupAnchor(moduleRect: CGRect(x: 700, y: 875, width: 40, height: 22), barRect: bar, screenFrame: screen)
    )
    #expect(centered.width == 280)
    #expect(centered.height == 200)
    #expect(centered.minX == 580)
    #expect(centered.maxY == bar.minY - 6)
    #expect(centered.minY == bar.minY - 6 - 200)

    let left = PopupGeometry.frame(
        size: size,
        anchor: PopupAnchor(moduleRect: CGRect(x: 0, y: 875, width: 30, height: 22), barRect: bar, screenFrame: screen)
    )
    #expect(left.minX == 8)

    let right = PopupGeometry.frame(
        size: size,
        anchor: PopupAnchor(moduleRect: CGRect(x: 1410, y: 875, width: 30, height: 22), barRect: bar, screenFrame: screen)
    )
    #expect(abs(Double(right.maxX) - Double(1440 - 8)) < 0.001)

    let shortScreen = CGRect(x: 0, y: 0, width: 800, height: 300)
    let shortBar = CGRect(x: 0, y: 272, width: 800, height: 28)
    let bottom = PopupGeometry.frame(
        size: CGSize(width: 280, height: 280),
        anchor: PopupAnchor(moduleRect: CGRect(x: 400, y: 275, width: 40, height: 22), barRect: shortBar, screenFrame: shortScreen)
    )
    #expect(bottom.minY == 8)
}

private func calendarPopupDocument() -> PopupDocument {
    let calendar = testCalendar(firstWeekday: 2)
    let today = utcDate(2026, 12, 21, calendar: calendar)
    return CalendarPopup.document(month: today, today: today, calendar: calendar)
}

@Test func calendarPopupDocumentHasNoSectionsOrEvents() {
    let document = calendarPopupDocument()
    #expect(document.width == CalendarPopup.calendarWidth)
    #expect(document.sections.isEmpty)
    #expect(document.footer == nil)
    #expect(document.calendar?.weeks[3][0]?.isToday == true)
}

@Test func clickResolverDefaultsAndOverrides() {
    #expect(ModuleClickResolver.destination(module: "clock", action: nil) == .popup(.clock))
    #expect(ModuleClickResolver.destination(module: "cpu", action: nil) == .popup(.cpu))
    #expect(ModuleClickResolver.destination(module: "ram", action: nil) == .popup(.ram))
    #expect(ModuleClickResolver.destination(module: "battery", action: nil) == .popup(.battery))
    #expect(ModuleClickResolver.destination(module: "wifi", action: nil) == .open(ModuleClickResolver.wifiSettingsTarget))
    #expect(ModuleClickResolver.destination(module: "focus", action: nil) == .open(ModuleClickResolver.focusSettingsTarget))
    #expect(ModuleClickResolver.destination(module: "keyboard", action: nil) == .open(ModuleClickResolver.keyboardSettingsTarget))
    #expect(ModuleClickResolver.destination(module: "front_app", action: nil) == .none)
    #expect(ModuleClickResolver.destination(module: "clock", action: Optional(ModuleClickAction.none)) == .none)
    #expect(ModuleClickResolver.destination(module: "clock", action: .open("/tmp/x")) == .open("/tmp/x"))
    #expect(ModuleClickResolver.destination(module: "wifi", action: .default) == .open(ModuleClickResolver.wifiSettingsTarget))
}

@Test func clickActionParsesAndSerializes() {
    #expect(ModuleClickAction.parse("default") == .default)
    #expect(ModuleClickAction.parse("none") == Optional(ModuleClickAction.none))
    #expect(ModuleClickAction.parse("open https://example.com") == .open("https://example.com"))
    #expect(ModuleClickAction.parse("open   /Applications/Safari.app  ") == .open("/Applications/Safari.app"))
    #expect(ModuleClickAction.parse("open ") == nil)
    #expect(ModuleClickAction.parse("open") == nil)
    #expect(ModuleClickAction.parse("bogus") == nil)
    #expect(ModuleClickAction.open("x-apple.systempreferences:com.apple.wifi-settings-extension").tomlValue
        == "open x-apple.systempreferences:com.apple.wifi-settings-extension")
}

@Test func clickTargetParsesURLsPathsAndBundleIDs() {
    #expect(ClickTarget.parse("x-apple.systempreferences:com.apple.wifi-settings-extension")
        == .url(URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension")!))
    #expect(ClickTarget.parse("https://example.com/a") == .url(URL(string: "https://example.com/a")!))
    #expect(ClickTarget.parse("/Applications/Safari.app") == .url(URL(fileURLWithPath: "/Applications/Safari.app")))
    #expect(ClickTarget.parse("com.apple.Safari") == .bundleID("com.apple.Safari"))
    #expect(ClickTarget.parse("   ") == nil)
    #expect(ClickTarget.parse("bad scheme:foo") == nil)
    if case .url(let url)? = ClickTarget.parse("~/Library/test") {
        #expect(url.isFileURL)
        #expect(url.path.hasSuffix("/Library/test"))
    } else {
        Issue.record("tilde path did not parse as a file URL")
    }
}
