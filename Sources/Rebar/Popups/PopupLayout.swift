import CoreGraphics
import Foundation

enum PopupDrawOp {
    case text(String, x: Double, centerY: Double, font: ResolvedFont, color: RGBA)
    case capsule(CGRect, cornerRadius: Double, color: RGBA)
}

struct PopupHitRegion: Equatable {
    var rect: CGRect
    var action: PopupAction
}

struct PopupLayout {
    var size: CGSize
    var drawOps: [PopupDrawOp]
    var hitRegions: [PopupHitRegion]
}

/// Turns a `PopupDocument` into drawing ops and click regions in bottom-left, y-up
/// view coordinates. All measurement goes through the shared `TextRenderer`.
@MainActor
enum PopupLayoutEngine {
    static func layout(
        document: PopupDocument,
        tokens: ThemeTokens,
        appearance: ColorAppearance,
        barFont: String,
        text: TextRenderer
    ) -> PopupLayout {
        let width = document.width
        let padding = PopupMetrics.padding
        let contentWidth = width - padding * 2
        let bodyFont = ResolvedFont(name: barFont, size: PopupMetrics.bodyFontSize, weight: .regular)
        let smallFont = ResolvedFont(name: barFont, size: PopupMetrics.smallFontSize, weight: .regular)
        let chevronFont = ResolvedFont(name: barFont, size: PopupMetrics.chevronFontSize, weight: .regular)
        let height = totalHeight(document)

        var ops: [PopupDrawOp] = []
        var hits: [PopupHitRegion] = []
        var yTop = height - padding
        var isFirstBlock = true

        func color(_ role: PopupColorRole) -> RGBA {
            resolve(role, tokens: tokens, appearance: appearance)
        }

        for section in document.sections {
            if !isFirstBlock { yTop -= PopupMetrics.sectionSpacing }
            isFirstBlock = false
            if let title = section.title {
                ops.append(.text(
                    title,
                    x: padding,
                    centerY: yTop - PopupMetrics.sectionTitleHeight / 2,
                    font: smallFont,
                    color: color(.faint)
                ))
                yTop -= PopupMetrics.sectionTitleHeight
            }
            for row in section.rows {
                let centerY = yTop - PopupMetrics.rowHeight / 2
                ops.append(.text(
                    row.label,
                    x: padding,
                    centerY: centerY,
                    font: bodyFont,
                    color: color(row.labelRole)
                ))
                let valueWidth = text.width(row.value, font: bodyFont)
                ops.append(.text(
                    row.value,
                    x: width - padding - valueWidth,
                    centerY: centerY,
                    font: bodyFont,
                    color: color(row.valueRole)
                ))
                yTop -= PopupMetrics.rowHeight
            }
        }

        if let calendar = document.calendar {
            if !isFirstBlock { yTop -= PopupMetrics.sectionSpacing }
            isFirstBlock = false
            layoutCalendar(
                calendar, into: &ops, hits: &hits, yTop: &yTop,
                width: width, padding: padding, contentWidth: contentWidth,
                bodyFont: bodyFont, smallFont: smallFont, chevronFont: chevronFont,
                color: color, text: text
            )
        }

        if let footer = document.footer {
            if !isFirstBlock { yTop -= PopupMetrics.footerTopGap }
            isFirstBlock = false
            let centerY = yTop - PopupMetrics.footerHeight / 2
            ops.append(.text(footer.title, x: padding, centerY: centerY, font: bodyFont, color: color(.accentText)))
            hits.append(PopupHitRegion(
                rect: CGRect(x: padding, y: yTop - PopupMetrics.footerHeight, width: contentWidth, height: PopupMetrics.footerHeight),
                action: footer.action
            ))
            yTop -= PopupMetrics.footerHeight
        }

        return PopupLayout(size: CGSize(width: width, height: height), drawOps: ops, hitRegions: hits)
    }

    private static func totalHeight(_ document: PopupDocument) -> Double {
        var height = PopupMetrics.padding * 2
        var isFirstBlock = true
        for section in document.sections {
            if !isFirstBlock { height += PopupMetrics.sectionSpacing }
            isFirstBlock = false
            if section.title != nil { height += PopupMetrics.sectionTitleHeight }
            height += Double(section.rows.count) * PopupMetrics.rowHeight
        }
        if document.calendar != nil {
            if !isFirstBlock { height += PopupMetrics.sectionSpacing }
            isFirstBlock = false
            height += PopupMetrics.calendarHeaderHeight + PopupMetrics.weekdayHeight
            height += Double(CalendarPopup.weekCount) * PopupMetrics.calendarRowHeight
        }
        if document.footer != nil {
            if !isFirstBlock { height += PopupMetrics.footerTopGap }
            height += PopupMetrics.footerHeight
        }
        return height
    }

    private static func layoutCalendar(
        _ calendar: CalendarMonthModel,
        into ops: inout [PopupDrawOp],
        hits: inout [PopupHitRegion],
        yTop: inout Double,
        width: Double,
        padding: Double,
        contentWidth: Double,
        bodyFont: ResolvedFont,
        smallFont: ResolvedFont,
        chevronFont: ResolvedFont,
        color: (PopupColorRole) -> RGBA,
        text: TextRenderer
    ) {
        // Month header: ‹ title ›
        let headerHeight = PopupMetrics.calendarHeaderHeight
        let headerCenter = yTop - headerHeight / 2
        let chevronHitWidth: Double = 24
        let leftHit = CGRect(x: padding, y: yTop - headerHeight, width: chevronHitWidth, height: headerHeight)
        let rightHit = CGRect(x: padding + contentWidth - chevronHitWidth, y: yTop - headerHeight, width: chevronHitWidth, height: headerHeight)
        let leftGlyph = "‹"
        let rightGlyph = "›"
        let leftWidth = text.width(leftGlyph, font: chevronFont)
        let rightWidth = text.width(rightGlyph, font: chevronFont)
        ops.append(.text(leftGlyph, x: leftHit.minX + (chevronHitWidth - leftWidth) / 2, centerY: headerCenter, font: chevronFont, color: color(.muted)))
        ops.append(.text(rightGlyph, x: rightHit.minX + (chevronHitWidth - rightWidth) / 2, centerY: headerCenter, font: chevronFont, color: color(.muted)))
        let titleWidth = text.width(calendar.title, font: bodyFont)
        ops.append(.text(calendar.title, x: width / 2 - titleWidth / 2, centerY: headerCenter, font: bodyFont, color: color(.text)))
        let titleHit = CGRect(x: width / 2 - titleWidth / 2 - 6, y: yTop - headerHeight, width: titleWidth + 12, height: headerHeight)
        hits.append(PopupHitRegion(rect: leftHit, action: .calendarPrevious))
        hits.append(PopupHitRegion(rect: titleHit, action: .calendarToday))
        hits.append(PopupHitRegion(rect: rightHit, action: .calendarNext))
        yTop -= headerHeight

        // Weekday symbols, rotated to the configured first weekday.
        let columnWidth = contentWidth / 7
        for (index, symbol) in calendar.weekdaySymbols.enumerated() {
            let symbolWidth = text.width(symbol, font: smallFont)
            let columnX = padding + Double(index) * columnWidth
            ops.append(.text(symbol, x: columnX + (columnWidth - symbolWidth) / 2, centerY: yTop - PopupMetrics.weekdayHeight / 2, font: smallFont, color: color(.faint)))
        }
        yTop -= PopupMetrics.weekdayHeight

        // Six fixed week rows keep the popup height stable while changing months.
        for week in calendar.weeks {
            let rowCenter = yTop - PopupMetrics.calendarRowHeight / 2
            for (column, cell) in week.enumerated() where column < 7 {
                guard let day = cell else { continue }
                let columnX = padding + Double(column) * columnWidth
                let label = String(day.day)
                let labelWidth = text.width(label, font: bodyFont)
                if day.isToday {
                    let capsule = CGRect(
                        x: columnX + (columnWidth - PopupMetrics.capsuleWidth) / 2,
                        y: rowCenter - PopupMetrics.capsuleHeight / 2,
                        width: PopupMetrics.capsuleWidth,
                        height: PopupMetrics.capsuleHeight
                    )
                    ops.append(.capsule(capsule, cornerRadius: PopupMetrics.capsuleRadius, color: color(.pillBgSelected)))
                }
                ops.append(.text(
                    label,
                    x: columnX + (columnWidth - labelWidth) / 2,
                    centerY: rowCenter,
                    font: bodyFont,
                    color: color(day.isToday ? .accentText : .text)
                ))
            }
            yTop -= PopupMetrics.calendarRowHeight
        }
    }

    static func resolve(_ role: PopupColorRole, tokens: ThemeTokens, appearance: ColorAppearance) -> RGBA {
        switch role {
        case .text: return tokens.text.resolve(appearance)
        case .muted: return tokens.textMuted.resolve(appearance)
        case .faint: return tokens.textFaint.resolve(appearance)
        case .accentText: return tokens.accentText.resolve(appearance)
        case .pillBgSelected: return tokens.pillBgSelected.resolve(appearance)
        case .warning: return tokens.warning.resolve(appearance)
        case .danger: return tokens.danger.resolve(appearance)
        case .success: return tokens.success.resolve(appearance)
        }
    }
}

/// Paints a popup layout into a Core Graphics context (bottom-left, y-up).
@MainActor
struct PopupPainter {
    let textRenderer: TextRenderer
    let scale: Double
    let drawOps: [PopupDrawOp]

    func draw(in context: CGContext) {
        for op in drawOps {
            switch op {
            case .text(let string, let x, let centerY, let font, let color):
                textRenderer.draw(string, font: font, color: color, x: x, centerY: centerY, scale: scale, in: context)
            case .capsule(let rect, let cornerRadius, let color):
                context.setFillColor(CGColor(srgbRed: CGFloat(color.r), green: CGFloat(color.g), blue: CGFloat(color.b), alpha: CGFloat(color.a)))
                let radius = max(0, min(cornerRadius, min(rect.width, rect.height) / 2))
                if radius <= 0 {
                    context.fill(rect)
                } else {
                    context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                    context.fillPath()
                }
            }
        }
    }
}
