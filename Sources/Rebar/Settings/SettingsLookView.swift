import AppKit
import Foundation

/// Bar: the strip itself (style, size, blur, displays, notch), spacing, text and pills.
@MainActor
final class SettingsBarPage: SettingsPage {
    init(model: SettingsConfigModel) {
        super.init(model: model, title: "Bar")
        let b = binder

        addSection(nil, rows: [
            SettingsRow("Style", control: b.choice(
                ["bar", "style"], [("solid", "Solid"), ("pills", "Pills"), ("none", "None")], segmented: true
            )),
            SettingsRow("Height", control: b.number(["bar", "height"], unit: "pt", min: 16, max: 64)),
            SettingsRow("Blur", description: "Frosted behind a solid bar, like the menu bar",
                        control: b.toggle(["bar", "blur"])),
            SettingsRow("Show on", control: b.choice(
                ["bar", "displays"], [("all", "All displays"), ("main", "Main display")], segmented: true
            )),
            SettingsRow("Notch", description: "Keeps the center clear of the camera housing",
                        control: b.choice(["bar", "notch"], [("avoid", "Avoid"), ("ignore", "Ignore")], segmented: true)),
        ])

        addSection("Spacing", rows: [
            SettingsRow("Edge padding", control: b.number(["bar", "padding"], unit: "pt", max: 200)),
            SettingsRow("Between modules", control: b.number(["bar", "gap"], unit: "pt", max: 200)),
        ])

        addSection("Text", rows: [
            SettingsRow("Font", description: "“system” is the menu bar font",
                        control: b.text(["bar", "font"], placeholder: "system")),
            SettingsRow("Size", control: b.number(["bar", "font_size"], unit: "pt", min: 8, max: 32)),
            SettingsRow("Weight", control: b.choice(
                ["bar", "font_weight"],
                [("regular", "Regular"), ("medium", "Medium"), ("semibold", "Semibold"), ("bold", "Bold")],
                segmented: false
            )),
            SettingsRow("Icon size", control: b.number(["bar", "icon_size"], unit: "pt", min: 8, max: 32)),
        ])

        addSection("Pills", rows: [
            SettingsRow("Height", control: b.number(["pill", "height"], unit: "pt", min: 8, max: 64)),
            SettingsRow("Corner radius", control: b.number(["pill", "radius"], unit: "pt", max: 32)),
            SettingsRow("Inner padding", control: b.number(["pill", "padding_x"], unit: "pt", max: 64)),
            SettingsRow("Border", control: b.toggle(["pill", "border"])),
        ])
        addCaption("Pills box each module when the style is Pills. The active workspace always uses this shape.")
    }

    required init?(coder: NSCoder) { nil }
}
