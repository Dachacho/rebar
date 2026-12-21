import Foundation

/// Now-playing module: `{artist}` / `{title}` formatted text with a music icon.
@MainActor
enum NowPlayingModule: BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.nowPlaying
        if ModuleSupport.hidden(cfg.common) { return [] }
        if context.state.privacyMode { return [] }
        guard let info = context.state.nowPlaying else { return [] }
        if !cfg.sources.contains(info.source) { return [] }
        if !info.isPlaying && cfg.hideWhenPaused { return [] }

        let artist = (info.artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (info.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if artist.isEmpty && title.isEmpty { return [] }

        var style = ModuleSupport.style(common: cfg.common, ctx: context, muted: true)
        // Paused (with hide_when_paused = false) steps down one tone: faint icon and text.
        if !info.isPlaying, cfg.common.color == nil { style.textColor = context.tokens.textFaint }
        if !info.isPlaying, cfg.common.iconColor == nil { style.iconColor = context.tokens.textFaint }
        let filled = ModuleSupport.fill(cfg.format, ["artist": artist, "title": title])
        let cleaned: String
        if artist.isEmpty || title.isEmpty {
            cleaned = cleanupSeparators(filled)
        } else {
            cleaned = filled
        }
        let label = ModuleSupport.truncate(cleaned, maxChars: cfg.maxChars)

        let textColor = style.textColor
        var elements: [RenderElement] = []
        if let icon = ModuleSupport.icon(common: cfg.common, defaultSymbol: "music.note", style: style) {
            elements.append(icon)
        }
        elements.append(ModuleSupport.text(label, style: style, color: textColor))
        return ModuleSupport.wrap(elements, style: style, ctx: context)
    }

    /// Drops leftover format separators when one of `{artist}` / `{title}` was empty,
    /// e.g. `" – Title"` → `"Title"`, and collapses runs of whitespace.
    private static func cleanupSeparators(_ text: String) -> String {
        let separators = CharacterSet.whitespacesAndNewlines
            .union(CharacterSet(charactersIn: "-\u{2013}\u{2014}"))
        let trimmed = text.trimmingCharacters(in: separators)
        return trimmed.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
