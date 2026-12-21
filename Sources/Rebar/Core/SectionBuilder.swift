import Foundation

/// Builds one display's `BarSections`: applies context rules to layout membership and adds the
/// privacy indicator at the start of the right section (SPEC §14.8). Pure over the frame context.
@MainActor
enum SectionBuilder {
    static let privacyIndicatorKey = "__privacy_indicator__"

    static func build(layout: LayoutConfig, context: ModuleContext) -> BarSections {
        let visibility = RuleEngine.visibility(
            rules: context.config.rules,
            facts: RuleEngine.facts(for: context)
        )
        var right = pills(layout.right, context: context, visibility: visibility)
        if context.state.privacyMode {
            right.insert(privacyIndicatorModel(context.resolved), at: 0)
        }
        return BarSections(
            left: pills(layout.left, context: context, visibility: visibility),
            center: pills(layout.center, context: context, visibility: visibility),
            right: right
        )
    }

    static func pills(
        _ slots: [LayoutSlot],
        context: ModuleContext,
        visibility: [String: Bool]
    ) -> [PillModel] {
        slots.compactMap { slot in
            let names = slot.names
            let shown = names.filter { visibility[$0] ?? true }
            let elements = shown.flatMap { ModuleEngine.render(name: $0, context: context) }
            guard !elements.isEmpty else { return nil }
            // Keep the original slot key when a rule hides one member of a group so existing
            // layers are reused; BarLayout recomputes geometry from the remaining elements.
            return PillModel(key: names.joined(separator: "|"), elements: elements, modules: shown)
        }
    }

    /// Faint `eye.slash` that marks privacy mode, placed first in the right section.
    static func privacyIndicatorModel(_ resolved: ResolvedConfig) -> PillModel {
        let element = RenderElement(
            .symbol("eye.slash", size: resolved.bar.iconSize, color: resolved.theme.tokens.textFaint)
        )
        return PillModel(key: privacyIndicatorKey, elements: [element], modules: [])
    }
}
