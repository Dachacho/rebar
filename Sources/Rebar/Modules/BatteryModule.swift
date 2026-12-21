import Foundation

/// Battery module: rounded integer percent filled into `{percent}`, warning color below threshold.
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
        let textColor = critical ? context.tokens.danger : (low ? context.tokens.warning : style.textColor)
        // Low battery is one state: semantic ink on the icon and the number together.
        if critical { style.iconColor = context.tokens.danger }
        else if low { style.iconColor = context.tokens.warning }

        var elements: [RenderElement] = []
        if let icon = ModuleSupport.icon(common: cfg.common, defaultSymbol: symbol(for: battery), style: style) {
            elements.append(icon)
        }
        elements.append(ModuleSupport.text(label, style: style, color: textColor))
        return ModuleSupport.wrap(elements, style: style, ctx: context)
    }

    /// SF Symbol for the current level: `battery.100.bolt` while charging, else nearest quarter.
    static func symbol(for battery: BatteryInfo) -> String {
        if battery.isCharging { return "battery.100.bolt" }
        switch battery.percent {
        case 88...: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }
}
