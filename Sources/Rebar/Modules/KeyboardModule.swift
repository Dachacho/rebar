import Foundation

/// Current keyboard input source (SPEC §14.6): `{short}` (US, ABC, RU) or `{name}`.
@MainActor
enum KeyboardModule: BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.keyboard
        guard !ModuleSupport.hidden(cfg.common) else { return [] }
        guard let info = context.state.keyboard else { return [] }
        if cfg.hideWhenSingle && info.enabledCount <= 1 { return [] }
        let style = ModuleSupport.style(common: cfg.common, ctx: context)
        let label = ModuleSupport.fill(cfg.format, ["short": info.shortName, "name": info.name])
        var elements: [RenderElement] = []
        if let icon = ModuleSupport.icon(common: cfg.common, defaultSymbol: nil, style: style) {
            elements.append(icon)
        }
        if !label.isEmpty {
            elements.append(ModuleSupport.text(label, style: style))
        }
        return ModuleSupport.wrap(elements, style: style, ctx: context)
    }
}
