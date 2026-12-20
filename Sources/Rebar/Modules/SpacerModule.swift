import Foundation

/// Fixed 8 pt gap (SPEC §6.1).
@MainActor
enum SpacerModule: BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.spacer
        guard !ModuleSupport.hidden(cfg.common) else { return [] }
        let style = ModuleSupport.style(common: cfg.common, ctx: context)
        return ModuleSupport.wrap([RenderElement(.space(8))], style: style, ctx: context)
    }
}
