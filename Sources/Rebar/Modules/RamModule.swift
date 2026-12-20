import Foundation

/// RAM module: rounded integer percent filled into `{value}`.
@MainActor
enum RamModule: BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.ram
        if ModuleSupport.hidden(cfg.common) { return [] }
        guard let percent = context.state.ramPercent else { return [] }

        let style = ModuleSupport.style(common: cfg.common, ctx: context, muted: true)
        let value = String(Int(percent.rounded()))
        let label = ModuleSupport.fill(cfg.format, ["value": value])

        var elements: [RenderElement] = []
        if let icon = ModuleSupport.icon(common: cfg.common, defaultSymbol: nil, style: style) {
            elements.append(icon)
        }
        elements.append(ModuleSupport.text(label, style: style))
        return ModuleSupport.wrap(elements, style: style, ctx: context)
    }
}
