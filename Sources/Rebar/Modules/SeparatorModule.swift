import Foundation

/// Vertical divider between modules (SPEC §6.1).
@MainActor
enum SeparatorModule: BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.separator
        guard !ModuleSupport.hidden(cfg.common) else { return [] }
        let style = ModuleSupport.style(common: cfg.common, ctx: context)
        let color = cfg.common.color ?? context.tokens.textFaint
        let element = ModuleSupport.text(cfg.glyph, style: style, color: color)
        return ModuleSupport.wrap([element], style: style, ctx: context)
    }
}
