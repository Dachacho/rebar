import Foundation

/// Clock module: muted strftime date, then the time (icon only when configured).
@MainActor
enum ClockModule: BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.clock
        if ModuleSupport.hidden(cfg.common) { return [] }

        let style = ModuleSupport.style(common: cfg.common, ctx: context)
        let label = format(cfg.format, date: context.now)
        let date = cfg.date.isEmpty ? "" : format(cfg.date, date: context.now)

        var elements: [RenderElement] = []
        if let icon = ModuleSupport.icon(common: cfg.common, defaultSymbol: nil, style: style) {
            elements.append(icon)
        }
        if !date.isEmpty {
            // Date and time read as one unit: only the 4 pt element gap separates them.
            elements.append(ModuleSupport.text(date, style: style, color: cfg.common.color ?? context.tokens.textMuted))
        }
        elements.append(ModuleSupport.text(label, style: style))
        return ModuleSupport.wrap(elements, style: style, ctx: context)
    }

    /// Formats `date` in the local timezone with C `strftime`, growing the buffer once
    /// (256 → 1024) if the result does not fit. Falls back to the raw format on failure.
    private static func format(_ template: String, date: Date) -> String {
        var seconds = time_t(date.timeIntervalSince1970)
        var local = tm()
        guard localtime_r(&seconds, &local) != nil else { return template }

        for capacity in [256, 1024] {
            var buffer = [CChar](repeating: 0, count: capacity)
            let count = template.withCString { formatPointer in
                strftime(&buffer, capacity, formatPointer, &local)
            }
            guard count > 0 else { continue }
            let bytes = buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
            return String(decoding: bytes, as: UTF8.self)
        }
        return template
    }
}
