import Foundation

/// Wi-Fi module: `wifi` / `wifi.slash` icon, optional `online` / `offline` label.
@MainActor
enum WifiModule: BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.wifi
        if ModuleSupport.hidden(cfg.common) { return [] }

        let style = ModuleSupport.style(common: cfg.common, ctx: context, muted: true)
        let connected = context.state.network.isConnected
        let defaultSymbol = connected ? "wifi" : "wifi.slash"
        // Offline is a state worth seeing: warning ink on icon and label together.
        let iconColor = connected ? style.iconColor : context.tokens.warning

        var elements: [RenderElement] = []
        if let glyph = cfg.common.iconGlyph, !glyph.isEmpty {
            let font = ResolvedFont(
                name: cfg.common.iconFont ?? style.fontName,
                size: style.iconSize,
                weight: style.weight
            )
            elements.append(RenderElement(.glyph(glyph, font: font, color: iconColor)))
        } else {
            let symbol = cfg.common.icon ?? defaultSymbol
            if !symbol.isEmpty {
                elements.append(
                    RenderElement(
                        .symbol(symbol, size: style.iconSize, color: iconColor),
                        weight: style.weight
                    )
                )
            }
        }

        if cfg.show == .iconLabel {
            let label = connected ? "online" : "offline"
            let labelColor = connected ? style.textColor : context.tokens.warning
            elements.append(ModuleSupport.text(label, style: style, color: labelColor))
        }
        return ModuleSupport.wrap(elements, style: style, ctx: context)
    }
}
