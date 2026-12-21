import Foundation

/// Battery module: an exact-level gauge and the percent, in status ink below the thresholds.
@MainActor
enum BatteryModule: BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.battery
        if ModuleSupport.hidden(cfg.common) { return [] }
        guard let battery = context.state.battery, battery.isPresent else { return [] }

        var style = ModuleSupport.style(common: cfg.common, ctx: context, muted: true)
        let value = String(Int(battery.percent.rounded()))
        let label = ModuleSupport.fill(cfg.format, ["percent": value])
        let critical = !battery.isCharging && battery.percent < cfg.criticalThreshold
        let low = !battery.isCharging && battery.percent < cfg.lowThreshold
        let textColor = critical ? context.tokens.danger : (low ? context.tokens.warning : cfg.common.color ?? context.tokens.text)
        // Low battery is one state: semantic ink on the icon and the number together.
        if critical { style.iconColor = context.tokens.danger }
        else if low { style.iconColor = context.tokens.warning }

        var elements: [RenderElement] = []
        if let icon = ModuleSupport.icon(common: cfg.common, defaultSymbol: nil, style: style) {
            elements.append(icon)
        } else if cfg.common.icon == nil {
            // Charging is the one healthy state with a colour, as in the macOS menu bar.
            elements.append(RenderElement(.battery(
                level: battery.percent / 100, charging: battery.isCharging, size: style.iconSize,
                color: style.iconColor, fill: battery.isCharging ? context.tokens.success : style.iconColor
            )))
        }
        elements.append(ModuleSupport.text(label, style: style, color: textColor))
        return ModuleSupport.wrap(elements, style: style, ctx: context)
    }
}
