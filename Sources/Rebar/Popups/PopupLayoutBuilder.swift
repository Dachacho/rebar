import CoreGraphics
import Foundation

/// Stacks popup blocks top to bottom (bottom-left origin, y up), with a hairline between them.
@MainActor
struct PopupLayoutBuilder {
    let width: Double
    let height: Double
    let text: TextRenderer
    let color: (PopupColorRole) -> RGBA
    private(set) var ops: [PopupDrawOp] = []
    private(set) var hits: [PopupHitRegion] = []

    private let body: ResolvedFont
    private let small: ResolvedFont
    private let headline: ResolvedFont
    private let chevron: ResolvedFont
    private var yTop: Double
    private var isFirst = true

    private let left = PopupMetrics.padding
    private var right: Double { width - PopupMetrics.padding }
    private var contentWidth: Double { right - left }

    init(width: Double, height: Double, fontName: String, text: TextRenderer, color: @escaping (PopupColorRole) -> RGBA) {
        self.width = width
        self.height = height
        self.text = text
        self.color = color
        body = ResolvedFont(name: fontName, size: PopupMetrics.bodyFontSize, weight: .regular)
        small = ResolvedFont(name: fontName, size: PopupMetrics.smallFontSize, weight: .regular)
        headline = ResolvedFont(name: fontName, size: PopupMetrics.headlineFontSize, weight: .regular)
        chevron = ResolvedFont(name: fontName, size: PopupMetrics.chevronFontSize, weight: .regular)
        yTop = height - PopupMetrics.padding
    }

    // MARK: - Blocks

    mutating func add(_ header: PopupHeader) {
        beginBlock()
        put(header.title, x: left, centerY: yTop - 6, font: small, role: .faint)
        let baselineRow = yTop - 31
        put(header.value, x: left, centerY: baselineRow, font: headline, role: header.valueRole)
        // The context sits on the number's baseline: caps centre lower by half the height gap.
        let capDelta = (PopupMetrics.headlineFontSize - PopupMetrics.bodyFontSize) * 0.705 / 2
        putRight(header.detail, maxX: right, centerY: baselineRow - capDelta, font: body, role: .muted)
        yTop -= PopupMetrics.headerHeight + PopupMetrics.meterGap
        meter(
            header.segments,
            in: CGRect(x: left, y: yTop - PopupMetrics.meterHeight, width: contentWidth, height: PopupMetrics.meterHeight)
        )
        yTop -= PopupMetrics.meterHeight
    }

    mutating func add(_ section: PopupSection) {
        beginBlock()
        if let title = section.title {
            put(title, x: left, centerY: yTop - 6, font: small, role: .faint)
            yTop -= PopupMetrics.sectionTitleHeight
        }
        for row in section.rows { add(row) }
    }

    mutating func add(_ footer: PopupFooter) {
        beginBlock()
        let rect = CGRect(x: left, y: yTop - PopupMetrics.footerHeight, width: contentWidth, height: PopupMetrics.footerHeight)
        put(footer.title, x: left, centerY: rect.midY, font: body, role: .accentText)
        putRight("›", maxX: right, centerY: rect.midY, font: chevron, role: .faint)
        hits.append(PopupHitRegion(rect: rect.insetBy(dx: 0, dy: -6), action: footer.action))
        yTop -= PopupMetrics.footerHeight
    }

    mutating func add(_ calendar: CalendarMonthModel) {
        beginBlock()
        addMonthHeader(calendar.title)
        let column = contentWidth / 7
        for (index, symbol) in calendar.weekdaySymbols.enumerated() {
            putCentered(
                symbol, midX: left + (Double(index) + 0.5) * column,
                centerY: yTop - PopupMetrics.weekdayHeight / 2, font: small, role: .faint
            )
        }
        yTop -= PopupMetrics.weekdayHeight

        // Six fixed week rows keep the popup height stable while changing months.
        for week in calendar.weeks {
            let centerY = yTop - PopupMetrics.calendarRowHeight / 2
            for (index, cell) in week.prefix(7).enumerated() {
                guard let day = cell else { continue }
                let midX = left + (Double(index) + 0.5) * column
                if day.isToday {
                    let capsule = CGRect(
                        x: midX - PopupMetrics.capsuleWidth / 2, y: centerY - PopupMetrics.capsuleHeight / 2,
                        width: PopupMetrics.capsuleWidth, height: PopupMetrics.capsuleHeight
                    )
                    ops.append(.capsule(capsule, cornerRadius: PopupMetrics.capsuleRadius, color: color(.accent)))
                }
                let role: PopupColorRole = day.isToday ? .onAccent : (day.isWeekend ? .faint : .text)
                putCentered(String(day.day), midX: midX, centerY: centerY, font: body, role: role)
            }
            yTop -= PopupMetrics.calendarRowHeight
        }
    }

    // MARK: - Pieces

    private mutating func beginBlock() {
        defer { isFirst = false }
        guard !isFirst else { return }
        let middle = yTop - PopupMetrics.sectionSpacing / 2
        ops.append(.capsule(
            CGRect(x: left, y: middle.rounded(.down), width: contentWidth, height: 0.5),
            cornerRadius: 0, color: color(.separator)
        ))
        yTop -= PopupMetrics.sectionSpacing
    }

    private mutating func add(_ row: PopupRow) {
        let centerY = yTop - PopupMetrics.rowHeight / 2
        var labelX = left
        if let swatch = row.swatch {
            let size = PopupMetrics.swatchSize
            ops.append(.capsule(
                CGRect(x: left, y: centerY - size / 2, width: size, height: size),
                cornerRadius: 2, color: color(swatch)
            ))
            labelX += size + PopupMetrics.swatchGap
        }
        put(row.label, x: labelX, centerY: centerY, font: body, role: row.labelRole)
        putRight(row.value, maxX: right, centerY: centerY, font: body, role: row.valueRole)
        if let fraction = row.fraction {
            let height = PopupMetrics.rowMeterHeight
            meter([.init(fraction: fraction, role: .faint)], in: CGRect(
                x: right - PopupMetrics.valueColumnWidth - PopupMetrics.rowMeterWidth, y: centerY - height / 2,
                width: PopupMetrics.rowMeterWidth, height: height
            ))
        }
        yTop -= PopupMetrics.rowHeight
    }

    /// Track plus segments drawn end to end, split by a 1 pt gap.
    private mutating func meter(_ segments: [PopupHeader.Segment], in rect: CGRect) {
        let radius = Double(rect.height) / 2
        ops.append(.capsule(rect, cornerRadius: radius, color: color(.track)))
        var x = Double(rect.minX)
        for segment in segments where segment.fraction.isFinite && segment.fraction > 0 {
            let available = Double(rect.maxX) - x
            guard available > 0 else { break }
            // Never narrower than its own round ends, so a tiny share is still a clean dot.
            let length = min(available, max(Double(rect.height), segment.fraction * Double(rect.width)))
            ops.append(.capsule(
                CGRect(x: x, y: rect.minY, width: length, height: rect.height),
                cornerRadius: radius, color: color(segment.role)
            ))
            x += length + 1
        }
    }

    private mutating func addMonthHeader(_ title: String) {
        let headerHeight = PopupMetrics.calendarHeaderHeight
        let centerY = yTop - headerHeight / 2
        let hitWidth = 28.0
        let previous = CGRect(x: left, y: yTop - headerHeight, width: hitWidth, height: headerHeight)
        let next = CGRect(x: right - hitWidth, y: yTop - headerHeight, width: hitWidth, height: headerHeight)
        putCentered("‹", midX: previous.midX, centerY: centerY, font: chevron, role: .muted)
        putCentered("›", midX: next.midX, centerY: centerY, font: chevron, role: .muted)
        putCentered(title, midX: width / 2, centerY: centerY, font: body, role: .text)
        let titleWidth = text.width(title, font: body)
        hits.append(PopupHitRegion(rect: previous, action: .calendarPrevious))
        hits.append(PopupHitRegion(
            rect: CGRect(x: width / 2 - titleWidth / 2 - 6, y: yTop - headerHeight, width: titleWidth + 12, height: headerHeight),
            action: .calendarToday
        ))
        hits.append(PopupHitRegion(rect: next, action: .calendarNext))
        yTop -= headerHeight
    }

    // MARK: - Text

    private mutating func put(_ string: String, x: Double, centerY: Double, font: ResolvedFont, role: PopupColorRole) {
        ops.append(.text(string, x: x, centerY: centerY, font: font, color: color(role)))
    }

    private mutating func putRight(_ string: String, maxX: Double, centerY: Double, font: ResolvedFont, role: PopupColorRole) {
        put(string, x: maxX - text.width(string, font: font), centerY: centerY, font: font, role: role)
    }

    private mutating func putCentered(_ string: String, midX: Double, centerY: Double, font: ResolvedFont, role: PopupColorRole) {
        put(string, x: midX - text.width(string, font: font) / 2, centerY: centerY, font: font, role: role)
    }
}
