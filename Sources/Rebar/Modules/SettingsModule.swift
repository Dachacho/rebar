import Foundation

/// Settings button (SPEC §14.4): SF Symbol `slider.horizontal.3` at `icon_size`,
/// `text_faint`, hover → `text`; click opens the settings window (milestone 12).
@MainActor
enum SettingsModule: BarModuleRenderer {
    static let defaultSymbol = "slider.horizontal.3"

    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.settings
        guard !ModuleSupport.hidden(cfg.common) else { return [] }
        var style = ModuleSupport.style(common: cfg.common, ctx: context)
        let hovered = context.hoveredModules.contains("settings")
        let color = cfg.common.color ?? (hovered ? context.tokens.text : context.tokens.textFaint)
        style.textColor = color
        if cfg.common.iconColor == nil { style.iconColor = color }
        guard let icon = ModuleSupport.icon(
            common: cfg.common,
            defaultSymbol: defaultSymbol,
            style: style
        ) else { return [] }
        return ModuleSupport.wrap([icon], style: style, ctx: context)
    }
}
