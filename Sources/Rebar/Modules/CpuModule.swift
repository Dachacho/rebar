import Foundation

/// CPU module: rounded integer percent filled into `{value}`.
@MainActor
enum CpuModule: BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.cpu
        if ModuleSupport.hidden(cfg.common) { return [] }
        guard let percent = context.state.cpuPercent else { return [] }

        let style = ModuleSupport.style(common: cfg.common, ctx: context, muted: true)
        let value = String(Int(percent.rounded()))

        var elements: [RenderElement] = []
        if let icon = ModuleSupport.icon(common: cfg.common, defaultSymbol: nil, style: style) {
            elements.append(icon)
        }
        elements += ModuleSupport.reading(cfg.format, value: value, style: style, common: cfg.common, ctx: context)
        return ModuleSupport.wrap(elements, style: style, ctx: context)
    }
}
