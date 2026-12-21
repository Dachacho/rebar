import Foundation

/// A `[modules.custom.<id>]` slot (SPEC §14.7). Values are pushed over the control
/// socket by `rebar set`; nothing is spawned or polled.
@MainActor
enum CustomModule {
    static func render(id: String, context: ModuleContext) -> [RenderElement] {
        guard let cfg = context.config.modules.custom[id] else { return [] }
        guard !ModuleSupport.hidden(cfg.common) else { return [] }
        if context.state.privacyMode && cfg.isPrivate { return [] }
        let value = context.state.custom[id] ?? CustomModuleValue()
        guard !value.hidden else { return [] }

        var style = ModuleSupport.style(common: cfg.common, ctx: context)
        if let customColor = value.color {
            let pair = customColor.resolve(context.tokens)
            style.textColor = pair
            style.iconColor = pair
        }

        var iconCommon = cfg.common
        if let pushedIcon = value.icon {
            iconCommon.icon = pushedIcon
            iconCommon.iconGlyph = nil
        }

        var elements: [RenderElement] = []
        if let icon = ModuleSupport.icon(common: iconCommon, defaultSymbol: nil, style: style) {
            elements.append(icon)
        }
        let label = ModuleSupport.fill(cfg.format, ["text": value.text ?? ""])
        if !label.isEmpty {
            elements.append(ModuleSupport.text(label, style: style))
        }
        guard !elements.isEmpty else { return [] }
        return ModuleSupport.wrap(elements, style: style, ctx: context)
    }
}
