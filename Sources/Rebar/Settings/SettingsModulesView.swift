import AppKit
import Foundation

/// Modules section: pick a module and edit every key of its table, generated
/// from `ConfigSchema` (toggles, steppers, pop-ups, text fields).
@MainActor
final class SettingsModulesView: SettingsSectionView {
    private weak var model: SettingsConfigModel?
    private let form: SettingsFormBuilder
    private let modulePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private var targets: [AnyObject] = []
    private var currentModule = "workspaces"

    init(model: SettingsConfigModel) {
        self.model = model
        self.form = SettingsFormBuilder(model: model)
        super.init(frame: .zero)

        addTitle("Modules")
        addCaption("Controls are generated from the config schema. Missing keys use defaults; writing a control adds the key to config.toml.")

        modulePopup.addItems(withTitles: SettingsSchema.moduleNames)
        modulePopup.widthAnchor.constraint(equalToConstant: 200).isActive = true
        let label = NSTextField(labelWithString: "Module")
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 180).isActive = true
        let row = NSStackView(views: [label, modulePopup])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        let target = ClosureTarget { [weak self] in
            guard let self, let title = self.modulePopup.selectedItem?.title else { return }
            self.currentModule = title
            self.rebuildForm()
        }
        targets.append(target)
        modulePopup.target = target
        modulePopup.action = #selector(ClosureTarget.fire)
        addFullWidth(row)
        rebuildForm()
    }

    required init?(coder: NSCoder) {
        nil
    }

    private func rebuildForm() {
        // Remove only the form rows after the header/popup by rebuilding the stack tail.
        form.clear()
        let fixedRows = 3
        while stack.arrangedSubviews.count > fixedRows {
            let view = stack.arrangedSubviews[stack.arrangedSubviews.count - 1]
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let keys = SettingsSchema.keys.filter { $0.tablePath == ["modules", currentModule] }
        for key in keys {
            guard let row = form.makeRow(for: key) else { continue }
            addFullWidth(row)
        }
        finishLayout()
    }

    override func refreshFromModel() {
        form.refresh()
    }
}
