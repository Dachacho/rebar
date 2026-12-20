import Foundation

/// Battery module: rounded integer percent filled into `{percent}`, warning color below threshold.
@MainActor
enum BatteryModule: BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.battery
        if ModuleSupport.hidden(cfg.common) { return [] }
        guard let battery = context.state.battery, battery.isPresent else { return [] }

        let style = ModuleSupport.style(common: cfg.common, ctx: context)
        let value = String(Int(battery.percent.rounded()))
        let label = ModuleSupport.fill(cfg.format, ["percent": value])
        let low = !battery.isCharging && battery.percent < cfg.lowThreshold
        let textColor = low ? context.tokens.warning : style.textColor

        var elements: [RenderElement] = []
        if let icon = ModuleSupport.icon(common: cfg.common, defaultSymbol: nil, style: style) {
            elements.append(icon)
        }
        elements.append(ModuleSupport.text(label, style: style, color: textColor))
        return ModuleSupport.wrap(elements, style: style, ctx: context)
    }
}
