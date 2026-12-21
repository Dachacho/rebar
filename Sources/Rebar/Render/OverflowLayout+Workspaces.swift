import Foundation

/// Shrinks the workspace row a step at a time instead of letting layout drop it whole.
extension OverflowLayout {
    /// Font and inks for text that overflow itself adds: a fallback id or the "…" marker.
    struct Ink {
        var font: ResolvedFont
        var faint: ColorPair
        var active: ColorPair

        init(_ resolved: ResolvedConfig) {
            let common = resolved.config.modules.workspaces.common
            font = ResolvedFont(
                name: common.font ?? resolved.bar.font, size: common.fontSize ?? resolved.bar.fontSize,
                weight: common.fontWeight ?? resolved.bar.fontWeight
            )
            faint = resolved.theme.tokens.textFaint
            active = resolved.theme.tokens.accentText
        }
    }

    static func shrinkWorkspaces(in sections: inout BarSections, side: Pressure, ink: Ink) -> Bool {
        if side != .right, shrink(&sections.left, ink: ink) { return true }
        return side != .left && shrink(&sections.right, ink: ink)
    }

    private static func shrink(_ pills: inout [PillModel], ink: Ink) -> Bool {
        for index in pills.indices where shrink(&pills[index].elements, ink: ink) { return true }
        return false
    }

    private static func shrink(_ elements: inout [RenderElement], ink: Ink) -> Bool {
        if elements.contains(where: { $0.workspaceChip != nil }) {
            return dropIcons(from: &elements, ink: ink) || dropFarthestChip(from: &elements, ink: ink)
        }
        // `background` / `padding_x` wrap the whole module in one chip.
        for index in elements.indices {
            guard case .chip(var children, background: let background, cornerRadius: let radius, paddingX: let padding)
                = elements[index].content, shrink(&children, ink: ink) else { continue }
            elements[index].content = .chip(children, background: background, cornerRadius: radius, paddingX: padding)
            return true
        }
        return false
    }

    /// Lowers the icon cap by one for every workspace. The cap never depends on which one is
    /// active, so a crowded row still holds still while switching.
    private static func dropIcons(from elements: inout [RenderElement], ink: Ink) -> Bool {
        let most = elements.map(iconCount).max() ?? 0
        guard most > 0 else { return false }
        for index in elements.indices where iconCount(elements[index]) == most {
            guard case .chip(var children, background: let background, cornerRadius: let radius, paddingX: let padding)
                = elements[index].content, let last = children.lastIndex(where: isIcon) else { continue }
            children.remove(at: last)
            // An icon-only chip (`label = "none"`) falls back to its id, never to nothing.
            if children.isEmpty, let marker = elements[index].workspaceChip {
                children = [RenderElement(.text(marker.id, font: ink.font, color: marker.isActive ? ink.active : ink.faint))]
            }
            elements[index].content = .chip(children, background: background, cornerRadius: radius, paddingX: padding)
        }
        return true
    }

    /// Removes the workspace farthest from the active one and marks the end of the row with "…".
    private static func dropFarthestChip(from elements: inout [RenderElement], ink: Ink) -> Bool {
        let chips = elements.indices.filter { elements[$0].workspaceChip != nil }
        let more = RenderElement(.text("…", font: ink.font, color: ink.faint))
        guard chips.count > 1, let last = chips.last else {
            // Down to the active workspace: even the marker makes room for it.
            guard let marker = elements.firstIndex(of: more) else { return false }
            elements.remove(at: marker)
            return true
        }
        let active = chips.first { elements[$0].workspaceChip?.isActive == true } ?? chips[0]
        guard let victim = chips.filter({ $0 != active }).max(by: { abs($0 - active) < abs($1 - active) }) else { return false }
        if !elements.contains(more) { elements.insert(more, at: last + 1) }
        elements.remove(at: victim)
        return true
    }

    private static func iconCount(_ element: RenderElement) -> Int {
        guard element.workspaceChip != nil,
              case .chip(let children, background: _, cornerRadius: _, paddingX: _) = element.content else { return 0 }
        return children.filter(isIcon).count
    }

    private static func isIcon(_ element: RenderElement) -> Bool {
        if case .appIcon = element.content { return true }
        return false
    }
}
