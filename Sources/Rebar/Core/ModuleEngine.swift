import Foundation

/// Dispatches a module name to its renderer.
enum ModuleEngine {
    @MainActor
    static func render(name: String, context: ModuleContext) -> [RenderElement] {
        switch name {
        case "workspaces": return WorkspacesModule.render(context)
        case "front_app": return FrontAppModule.render(context)
        case "now_playing": return NowPlayingModule.render(context)
        case "clock": return ClockModule.render(context)
        case "cpu": return CpuModule.render(context)
        case "ram": return RamModule.render(context)
        case "battery": return BatteryModule.render(context)
        case "wifi": return WifiModule.render(context)
        case "separator": return SeparatorModule.render(context)
        case "spacer": return SpacerModule.render(context)
        case "focus": return FocusModule.render(context)
        case "keyboard": return KeyboardModule.render(context)
        case "settings": return SettingsModule.render(context)
        default:
            let prefix = "custom."
            if name.hasPrefix(prefix) {
                return CustomModule.render(id: String(name.dropFirst(prefix.count)), context: context)
            }
            return []
        }
    }
}
