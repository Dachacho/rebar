import Foundation

/// Pure layout/module dispatch helpers for `BarController` (kept out of the main file).
extension BarController {
    static func buildSections(layout: LayoutConfig, context: ModuleContext) -> BarSections {
        BarSections(
            left: pills(layout.left, context: context),
            center: pills(layout.center, context: context),
            right: pills(layout.right, context: context)
        )
    }

    static func pills(_ slots: [LayoutSlot], context: ModuleContext) -> [PillModel] {
        slots.compactMap { slot in
            let names = slot.names
            let elements = names.flatMap { ModuleEngine.render(name: $0, context: context) }
            guard !elements.isEmpty else { return nil }
            return PillModel(key: names.joined(separator: "|"), elements: elements)
        }
    }

    static func badgeText(for error: ConfigError) -> String {
        if let line = error.line, let column = error.column {
            return "config error \(line):\(column)"
        }
        if let line = error.line {
            return "config error \(line)"
        }
        return "config error"
    }
}
