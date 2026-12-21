import Foundation

/// Frontmost application icon + name (SPEC §4.1, §6.1).
@MainActor
enum FrontAppModule: BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.frontApp
        guard !ModuleSupport.hidden(cfg.common) else { return [] }
        guard let app = context.state.frontApp else { return [] }
        let style = ModuleSupport.style(common: cfg.common, ctx: context, weight: context.resolved.theme.styleOverrides?.emphasisWeight)

        var elements: [RenderElement] = []
        if cfg.icon {
            elements.append(RenderElement(.appIcon(pid: app.pid, size: style.iconSize)))
        }
        // Privacy mode hides the app name; the icon stays when configured.
        if !context.state.privacyMode {
            let name = ModuleSupport.truncate(app.name, maxChars: cfg.maxChars)
            elements.append(ModuleSupport.text(name, style: style))
        }
        guard !elements.isEmpty else { return [] }
        return ModuleSupport.wrap(elements, style: style, ctx: context)
    }
}
