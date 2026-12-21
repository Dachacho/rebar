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
        var builder = PopupLayoutBuilder(
            width: document.width, height: totalHeight(document), fontName: barFont, text: text,
            color: { resolve($0, tokens: tokens, appearance: appearance) }
        )
        if let header = document.header { builder.add(header) }
        for section in document.sections { builder.add(section) }
        if let calendar = document.calendar { builder.add(calendar) }
        if let footer = document.footer { builder.add(footer) }
        return PopupLayout(
            size: CGSize(width: document.width, height: builder.height),
            drawOps: builder.ops, hitRegions: builder.hits
        )
    }

    private static func totalHeight(_ document: PopupDocument) -> Double {
        var blocks: [Double] = []
        if document.header != nil {
            blocks.append(PopupMetrics.headerHeight + PopupMetrics.meterGap + PopupMetrics.meterHeight)
        }
        blocks += document.sections.map { section in
            (section.title == nil ? 0 : PopupMetrics.sectionTitleHeight) + Double(section.rows.count) * PopupMetrics.rowHeight
        }
        if document.calendar != nil {
            blocks.append(PopupMetrics.calendarHeaderHeight + PopupMetrics.weekdayHeight
                + Double(CalendarPopup.weekCount) * PopupMetrics.calendarRowHeight)
        }
        if document.footer != nil { blocks.append(PopupMetrics.footerHeight) }
        return PopupMetrics.padding * 2 + blocks.reduce(0, +)
            + PopupMetrics.sectionSpacing * Double(max(0, blocks.count - 1))
    }

    static func resolve(_ role: PopupColorRole, tokens: ThemeTokens, appearance: ColorAppearance) -> RGBA {
        switch role {
        case .text: return tokens.text.resolve(appearance)
        case .muted: return tokens.textMuted.resolve(appearance)
        case .faint: return tokens.textFaint.resolve(appearance)
        case .accentText: return tokens.accentText.resolve(appearance)
        case .accent: return tokens.accent.resolve(appearance)
        case .onAccent: return tokens.onAccent.resolve(appearance)
        case .track: return tokens.pillBgSelected.resolve(appearance)
        case .separator: return tokens.pillBorder.resolve(appearance)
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
