import Foundation

/// Focus/DND indicator (SPEC §14.6). Hidden when no Focus is on or when the user
/// has not opted in (`enabled = true`, because the source needs Full Disk Access).
@MainActor
enum FocusModule: BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.focus
        guard cfg.enabled else { return [] }
        guard !ModuleSupport.hidden(cfg.common) else { return [] }
        guard let info = context.state.focus else { return [] }
        let style = ModuleSupport.style(common: cfg.common, ctx: context, muted: true)
        let symbol = info.symbol?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let defaultSymbol = symbol.isEmpty ? "moon.fill" : symbol
        guard let icon = ModuleSupport.icon(common: cfg.common, defaultSymbol: defaultSymbol, style: style) else {
            return []
        }
        return ModuleSupport.wrap([icon], style: style, ctx: context)
    }
}
