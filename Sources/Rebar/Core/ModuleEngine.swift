import Foundation

/// Dispatches a module name to its renderer.
enum ModuleEngine {
    @MainActor
    static func render(name: String, context: ModuleContext) -> [RenderElement] {
        switch name {
        case "workspaces": WorkspacesModule.render(context)
        case "front_app": FrontAppModule.render(context)
        case "now_playing": NowPlayingModule.render(context)
        case "clock": ClockModule.render(context)
        case "cpu": CpuModule.render(context)
        case "ram": RamModule.render(context)
        case "battery": BatteryModule.render(context)
        case "wifi": WifiModule.render(context)
        case "separator": SeparatorModule.render(context)
        case "spacer": SpacerModule.render(context)
        default: []
        }
    }
}
