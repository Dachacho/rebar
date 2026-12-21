import AppKit
import Foundation

/// Theme colors section: a dark and a light color well for every token of the
/// current theme, writing `[themes.<name>]` overrides, plus Reset per token.
@MainActor
final class SettingsThemeColorsView: SettingsSectionView {
    private weak var model: SettingsConfigModel?
    private var targets: [AnyObject] = []
    private var darkWells: [String: NSColorWell] = [:]
    private var lightWells: [String: NSColorWell] = [:]
    private let caption = NSTextField(wrappingLabelWithString: "")

    init(model: SettingsConfigModel) {
        self.model = model
        super.init(frame: .zero)

        addTitle("Theme colors")
        caption.font = .systemFont(ofSize: 11)
        caption.textColor = .secondaryLabelColor
        caption.preferredMaxLayoutWidth = 460
        addFullWidth(caption)

        for token in SettingsSchema.themeTokenNames {
            let nameLabel = NSTextField(labelWithString: token)
            nameLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            nameLabel.alignment = .right
            nameLabel.widthAnchor.constraint(equalToConstant: 160).isActive = true

            let dark = NSColorWell()
            dark.translatesAutoresizingMaskIntoConstraints = false
            dark.widthAnchor.constraint(equalToConstant: 46).isActive = true
            dark.heightAnchor.constraint(equalToConstant: 24).isActive = true
            let light = NSColorWell()
            light.translatesAutoresizingMaskIntoConstraints = false
            light.widthAnchor.constraint(equalToConstant: 46).isActive = true
            light.heightAnchor.constraint(equalToConstant: 24).isActive = true

            let darkLabel = NSTextField(labelWithString: "dark")
            darkLabel.font = .systemFont(ofSize: 10)
            darkLabel.textColor = .secondaryLabelColor
            let lightLabel = NSTextField(labelWithString: "light")
            lightLabel.font = .systemFont(ofSize: 10)
            lightLabel.textColor = .secondaryLabelColor

            let darkTarget = ColorClosureTarget { [weak self] color in
                self?.colorChanged(token: token, dark: color)
            }
            let lightTarget = ColorClosureTarget { [weak self] color in
                self?.colorChanged(token: token, light: color)
            }
            targets.append(darkTarget)
            targets.append(lightTarget)
            dark.target = darkTarget
            dark.action = #selector(ColorClosureTarget.fire(_:))
            light.target = lightTarget
            light.action = #selector(ColorClosureTarget.fire(_:))
            darkWells[token] = dark
            lightWells[token] = light

            let reset = NSButton(title: "Reset", target: nil, action: nil)
            reset.bezelStyle = .rounded
            let resetTarget = ClosureTarget { [weak self] in
                self?.model?.resetThemeToken(token)
            }
            targets.append(resetTarget)
            reset.target = resetTarget
            reset.action = #selector(ClosureTarget.fire)

            let row = NSStackView(views: [nameLabel, darkLabel, dark, lightLabel, light, reset])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 6
            addFullWidth(row)
        }
        refreshFromModel()
        finishLayout()
    }

    required init?(coder: NSCoder) {
        nil
    }

    private func colorChanged(token: String, dark: NSColor? = nil, light: NSColor? = nil) {
        guard let model, let current = model.themePair(for: token) else { return }
        let next: ColorPair
        if let dark {
            next = ColorPair(dark: SettingsColor.rgba(from: dark), light: current.light)
        } else if let light {
            next = ColorPair(dark: current.dark, light: SettingsColor.rgba(from: light))
        } else {
            return
        }
        model.setThemeToken(token, pair: next)
    }

    override func refreshFromModel() {
        guard let model else { return }
        caption.stringValue = "Overrides are written to [themes.\(model.config.theme)] for \(model.config.theme). Reset removes the override."
        for token in SettingsSchema.themeTokenNames {
            guard let pair = model.themePair(for: token) else { continue }
            if let dark = darkWells[token], !dark.isActive {
                dark.color = SettingsColor.nsColor(from: pair.dark)
            }
            if let light = lightWells[token], !light.isActive {
                light.color = SettingsColor.nsColor(from: pair.light)
            }
        }
        needsLayout = true
    }
}
