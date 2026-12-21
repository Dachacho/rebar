import Foundation

/// Common per-module style resolved against the bar config and theme (SPEC §6.2).
struct ResolvedModuleStyle: Sendable, Equatable {
    var fontName: String
    var fontSize: Double
    var weight: FontWeight
    var textColor: ColorPair
    var iconColor: ColorPair
    var background: ColorPair?
    var paddingX: Double?
    var iconSize: Double

    var font: ResolvedFont {
        ResolvedFont(name: fontName, size: fontSize, weight: weight)
    }
}

/// Shared helpers for module renderers.
enum ModuleSupport {
    /// `muted` modules (secondary info) default to `text_muted` instead of `text`.
    /// `weight` is the module's own default (e.g. bold front app), below `font_weight`.
    static func style(
        common: CommonModuleConfig, ctx: ModuleContext, muted: Bool = false, weight: FontWeight? = nil
    ) -> ResolvedModuleStyle {
        let bar = ctx.resolved.bar
        let textColor = common.color ?? (muted ? ctx.tokens.textMuted : ctx.tokens.text)
        return ResolvedModuleStyle(
            fontName: common.font ?? bar.font,
            fontSize: common.fontSize ?? bar.fontSize,
            weight: common.fontWeight ?? weight ?? bar.fontWeight,
            textColor: textColor,
            iconColor: common.iconColor ?? textColor,
            background: common.background,
            paddingX: common.paddingX,
            iconSize: bar.iconSize
        )
    }

    /// Builds the module's icon element from `icon_glyph` / `icon` / module default.
    static func icon(
        common: CommonModuleConfig,
        defaultSymbol: String?,
        style: ResolvedModuleStyle
    ) -> RenderElement? {
        if let glyph = common.iconGlyph, !glyph.isEmpty {
            let font = ResolvedFont(
                name: common.iconFont ?? style.fontName,
                size: style.iconSize,
                weight: style.weight
            )
            return RenderElement(.glyph(glyph, font: font, color: style.iconColor))
        }
        if let symbol = common.icon ?? defaultSymbol, !symbol.isEmpty {
            return RenderElement(.symbol(symbol, size: style.iconSize, color: style.iconColor), weight: style.weight)
        }
        return nil
    }

    static func text(
        _ string: String,
        style: ResolvedModuleStyle,
        color: ColorPair? = nil
    ) -> RenderElement {
        RenderElement(.text(string, font: style.font, color: color ?? style.textColor))
    }

    /// A labelled number ("CPU 8%"): the label steps back to `text_faint` so the value leads,
    /// like the clock's date and time. One run when `color` is set or there is no label.
    static func reading(
        _ format: String, value: String, style: ResolvedModuleStyle, common: CommonModuleConfig, ctx: ModuleContext
    ) -> [RenderElement] {
        let whole = [text(fill(format, ["value": value]), style: style)]
        guard common.color == nil, let slot = format.range(of: "{value}") else { return whole }
        let label = format[..<slot.lowerBound]
        guard label.last == " " else { return whole }
        let name = label.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return whole }
        return [
            text(name, style: style, color: ctx.tokens.textFaint),
            text(fill(String(format[slot.lowerBound...]), ["value": value]), style: style, color: ctx.tokens.text),
        ]
    }

    static func truncate(_ text: String, maxChars: Int) -> String {
        guard maxChars > 0 else { return text }
        guard text.count > maxChars else { return text }
        if maxChars == 1 { return "…" }
        return String(text.prefix(maxChars - 1)) + "…"
    }

    /// Replaces `{key}` placeholders in `template`.
    static func fill(_ template: String, _ values: [String: String]) -> String {
        var output = template
        for (key, value) in values {
            output = output.replacingOccurrences(of: "{\(key)}", with: value)
        }
        return output
    }

    static func hidden(_ common: CommonModuleConfig) -> Bool {
        common.hidden == true
    }

    /// Applies `background` / `padding_x` from the common keys by wrapping the module's
    /// elements in a chip. Returns the elements unchanged when neither key is set.
    static func wrap(
        _ elements: [RenderElement],
        style: ResolvedModuleStyle,
        ctx: ModuleContext
    ) -> [RenderElement] {
        guard !elements.isEmpty else { return elements }
        guard style.background != nil || style.paddingX != nil else { return elements }
        return [
            RenderElement(
                .chip(
                    elements,
                    background: style.background,
                    cornerRadius: ctx.resolved.pill.radius,
                    paddingX: style.paddingX ?? 0
                )
            ),
        ]
    }
}
