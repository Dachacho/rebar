import Foundation

/// Overflow resolution for the bar (SPEC §14.11): when the left and right sections do not
/// fit (including the space clamped away by a notch), give up the least useful content first:
/// `now_playing` text, then `front_app` text, then workspace app icons, then workspace ids
/// far from the active one. The active workspace always stays.
@MainActor
enum OverflowLayout {
    static let truncationPriority = ["now_playing", "front_app"]

    /// Which side has to shrink. A notch splits the bar, so shortening the other side is useless.
    enum Pressure { case left, right, both }

    /// Returns `sections` with low-priority content removed until the layout fits, or until
    /// there is nothing left to give up.
    static func resolve(
        sections: BarSections,
        badgeModel: PillModel?,
        bar: BarConfig,
        pill: PillConfig,
        resolved: ResolvedConfig,
        geometry: BarScreenGeometry,
        text: TextRenderer
    ) -> BarSections {
        var result = sections
        let ink = Ink(resolved)
        for _ in 0..<512 {
            guard let side = pressure(
                sections: result, badgeModel: badgeModel, bar: bar, pill: pill, geometry: geometry, text: text
            ) else { break }
            let shrunk = truncationPriority.contains { shorten(module: $0, in: &result, side: side) }
                || shrinkWorkspaces(in: &result, side: side, ink: ink)
            if !shrunk { break }
        }
        return result
    }

    /// The side that crosses its notch-side limit, `both` when they collide, nil when all fits.
    static func pressure(
        sections: BarSections,
        badgeModel: PillModel?,
        bar: BarConfig,
        pill: PillConfig,
        geometry: BarScreenGeometry,
        text: TextRenderer
    ) -> Pressure? {
        let barWidth = geometry.width
        let padding = bar.padding
        let gap = bar.gap
        let leftModels = sections.left.filter { !$0.elements.isEmpty }
        let rightModels = sections.right.filter { !$0.elements.isEmpty }
        let notch = geometry.notchBounds(avoid: bar.notch == .avoid)
        let leftLimit = notch?.left ?? (barWidth - padding)
        let rightMin = notch?.right ?? padding

        let leftWidths = leftModels.map { width(of: $0, pill: pill, text: text) }
        let leftTotal = leftWidths.reduce(0, +) + gap * Double(max(0, leftModels.count - 1))
        let leftEnd = padding + leftTotal
        if !leftModels.isEmpty, leftEnd > leftLimit + 0.001 { return notch == nil ? .both : .left }

        var rightEnd = barWidth - padding
        if let badgeModel {
            rightEnd -= width(of: badgeModel, pill: pill, text: text) + gap
        }
        let rightWidths = rightModels.map { width(of: $0, pill: pill, text: text) }
        let rightTotal = rightWidths.reduce(0, +) + gap * Double(max(0, rightModels.count - 1))
        let rightStart = rightEnd - rightTotal
        if !rightModels.isEmpty, rightStart < rightMin - 0.001 { return notch == nil ? .both : .right }

        if !leftModels.isEmpty {
            let rightBoundary = rightModels.isEmpty ? rightEnd : rightStart
            let requiredGap = (rightModels.isEmpty && badgeModel == nil) ? 0 : gap
            if leftEnd + requiredGap > rightBoundary + 0.001 { return .both }
        }
        return nil
    }

    private static func width(of model: PillModel, pill: PillConfig, text: TextRenderer) -> Double {
        BarLayout.stackWidth(model.elements, text: text) + pill.paddingX * 2
    }

    // MARK: - Truncation

    private static func shorten(module: String, in sections: inout BarSections, side: Pressure) -> Bool {
        if side != .right, shortenFirstText(in: &sections.left, module: module) { return true }
        if side == .both, shortenFirstText(in: &sections.center, module: module) { return true }
        return side != .left && shortenFirstText(in: &sections.right, module: module)
    }

    private static func shortenFirstText(in pills: inout [PillModel], module: String) -> Bool {
        for index in pills.indices where pillMatches(pills[index].key, module: module) {
            var elements = pills[index].elements
            guard shortenTextElement(in: &elements) else { continue }
            if elements.isEmpty {
                pills.remove(at: index)
            } else {
                pills[index].elements = elements
            }
            return true
        }
        return false
    }

    private static func pillMatches(_ key: String, module: String) -> Bool {
        key.split(separator: "|").contains { $0 == module }
    }

    /// Shortens the first non-empty text element (recursing into chips) by one character.
    private static func shortenTextElement(in elements: inout [RenderElement]) -> Bool {
        for index in elements.indices {
            let (found, replacement) = shortened(elements[index])
            if found {
                if let replacement {
                    elements[index] = replacement
                } else {
                    elements.remove(at: index)
                }
                return true
            }
        }
        return false
    }

    private static func shortened(_ element: RenderElement) -> (found: Bool, element: RenderElement?) {
        switch element.content {
        case let .text(string, font: font, color: color):
            guard !string.isEmpty else { return (false, element) }
            let next = shortened(string)
            guard !next.isEmpty else { return (true, nil) }
            var copy = element
            copy.content = .text(next, font: font, color: color)
            return (true, copy)
        case let .chip(children, background: background, cornerRadius: radius, paddingX: padding):
            var updated = children
            guard shortenTextElement(in: &updated) else { return (false, element) }
            guard !updated.isEmpty else { return (true, nil) }
            var copy = element
            copy.content = .chip(updated, background: background, cornerRadius: radius, paddingX: padding)
            return (true, copy)
        default:
            return (false, element)
        }
    }

    /// One truncation step: drops one character, keeping a trailing ellipsis.
    static func shortened(_ string: String) -> String {
        guard !string.isEmpty else { return "" }
        if string == "…" { return "" }
        if string.hasSuffix("…") {
            let base = String(string.dropLast())
            return base.count <= 1 ? "" : String(base.dropLast()) + "…"
        }
        let base = String(string.dropLast())
        return base.isEmpty ? "" : base + "…"
    }
}
