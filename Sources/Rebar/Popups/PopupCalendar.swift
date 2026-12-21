import Foundation

/// Pure month-grid math for the clock popup (SPEC §14.5, decision 37).
enum CalendarPopup {
    static let weekCount = 6
    static let calendarWidth: Double = 248

    /// Gregorian calendar configured with the configured first weekday. `locale`
    /// follows the system's `Calendar.firstWeekday`; explicit values override it.
    static func calendar(
        firstWeekday: FirstWeekday,
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = timeZone
        if let index = firstWeekdayIndex(firstWeekday) {
            calendar.firstWeekday = index
        }
        return calendar
    }

    /// Calendar's weekday index (1 = Sunday ... 7 = Saturday) for a config value.
    static func firstWeekdayIndex(_ setting: FirstWeekday) -> Int? {
        switch setting {
        case .locale: return nil
        case .sunday: return 1
        case .monday: return 2
        case .tuesday: return 3
        case .wednesday: return 4
        case .thursday: return 5
        case .friday: return 6
        case .saturday: return 7
        }
    }

    /// Start of the month containing `date` in `calendar`.
    static func monthStart(containing date: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.year, .month], from: date)
        var first = DateComponents()
        first.calendar = calendar
        first.timeZone = calendar.timeZone
        first.year = parts.year
        first.month = parts.month
        first.day = 1
        return calendar.date(from: first) ?? date
    }

    static func addingMonths(_ delta: Int, to monthStart: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .month, value: delta, to: monthStart) ?? monthStart
    }

    /// Builds the six-week grid for the month containing `month`.
    static func monthModel(containing month: Date, today: Date, calendar: Calendar) -> CalendarMonthModel {
        let start = monthStart(containing: month, calendar: calendar)
        let parts = calendar.dateComponents([.year, .month], from: start)
        let year = parts.year ?? 1970
        let monthNumber = parts.month ?? 1
        let todayParts = calendar.dateComponents([.year, .month, .day], from: today)
        let showsTodayMonth = todayParts.year == year && todayParts.month == monthNumber

        let dayRange = calendar.range(of: .day, in: .month, for: start) ?? 1..<1
        let dayCount = dayRange.count
        let firstWeekdayOfMonth = calendar.component(.weekday, from: start)
        let firstColumn = calendar.firstWeekday
        let leading = (firstWeekdayOfMonth - firstColumn + 7) % 7

        // Weekday numbers of the locale's weekend, as grid columns.
        let weekendColumns = Set((0..<7).filter { column in
            let day = calendar.date(byAdding: .day, value: column - leading, to: start)
            return day.map(calendar.isDateInWeekend) ?? false
        })

        var cells: [CalendarDayModel?] = []
        cells.reserveCapacity(weekCount * 7)
        for index in 0..<(weekCount * 7) {
            let day = index - leading + 1
            if index >= leading, day <= dayCount {
                let isToday = showsTodayMonth && todayParts.day == day
                cells.append(CalendarDayModel(
                    day: day, isToday: isToday, isWeekend: weekendColumns.contains(index % 7)
                ))
            } else {
                cells.append(nil)
            }
        }
        let weeks = (0..<weekCount).map { row in
            Array(cells[(row * 7)..<(row * 7 + 7)])
        }

        let symbols = calendar.shortWeekdaySymbols
        let startIndex = max(0, firstColumn - 1)
        let weekdaySymbols = (0..<7).map { offset in
            symbols[(startIndex + offset) % symbols.count]
        }

        return CalendarMonthModel(
            year: year,
            month: monthNumber,
            title: title(for: start, calendar: calendar),
            weekdaySymbols: weekdaySymbols,
            weeks: weeks
        )
    }

    private static func title(for date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? .current
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return formatter.string(from: date)
    }

    /// Clock popup document: the month grid only, no events (decision 37).
    static func document(month: Date, today: Date, calendar: Calendar) -> PopupDocument {
        let model = monthModel(containing: month, today: today, calendar: calendar)
        return PopupDocument(width: calendarWidth, sections: [], calendar: model, footer: nil)
    }
}
