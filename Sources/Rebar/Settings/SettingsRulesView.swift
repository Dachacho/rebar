import AppKit
import Foundation

/// Rules & privacy section: privacy auto toggle and a list of `[[rules]]`
/// entries with add/remove and detail editing.
@MainActor
final class SettingsRulesView: SettingsSectionView, NSTableViewDataSource, NSTableViewDelegate {
    private weak var model: SettingsConfigModel?
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let privacyCheck = NSButton(checkboxWithTitle: "Auto privacy mode while sharing or recording", target: nil, action: nil)
    private let addButton = NSButton(title: "Add rule", target: nil, action: nil)
    private let removeButton = NSButton(title: "Remove", target: nil, action: nil)
    private let powerPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let displayPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let privacyPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let appField = NSTextField(string: "")
    private let hideField = NSTextField(string: "")
    private let showField = NSTextField(string: "")
    private let detailLabel = NSTextField(labelWithString: "Select a rule to edit it.")
    private var targets: [AnyObject] = []
    private var selectedIndex = -1
    private var editingEnabled = true
    private var updatingControls = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    convenience init(model: SettingsConfigModel) {
        self.init(frame: .zero)
        self.model = model
        build()
    }

    required init?(coder: NSCoder) {
        nil
    }

    private func build() {
        addTitle("Rules & privacy")
        privacyCheck.target = self
        privacyCheck.action = #selector(privacyToggled)
        addFullWidth(privacyCheck)
        addCaption("Privacy mode hides now_playing, front_app names, workspace app icons and private custom modules.")

        table.headerView = nil
        table.rowHeight = 22
        table.allowsMultipleSelection = false
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("rule"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.documentView = table
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: 460).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 120).isActive = true
        addFullWidth(scroll)

        addButton.bezelStyle = .rounded
        removeButton.bezelStyle = .rounded
        let buttonRow = NSStackView(views: [addButton, removeButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8
        addFullWidth(buttonRow)

        let addTarget = ClosureTarget { [weak self] in
            guard let self, let model = self.model else { return }
            let wasEmpty = model.rules.isEmpty
            model.addRule()
            if wasEmpty || model.rules.count > self.selectedIndex + 1 {
                self.selectedIndex = model.rules.count - 1
                self.table.selectRowIndexes(IndexSet(integer: self.selectedIndex), byExtendingSelection: false)
            }
            self.refreshFromModel()
        }
        let removeTarget = ClosureTarget { [weak self] in
            guard let self, let model = self.model, self.selectedIndex >= 0, self.selectedIndex < model.rules.count else { return }
            let index = self.selectedIndex
            model.removeRule(at: index)
            self.selectedIndex = min(index, model.rules.count - 1)
            self.refreshFromModel()
        }
        targets.append(addTarget)
        targets.append(removeTarget)
        addButton.target = addTarget
        addButton.action = #selector(ClosureTarget.fire)
        removeButton.target = removeTarget
        removeButton.action = #selector(ClosureTarget.fire)

        powerPopup.addItems(withTitles: ["Any power", "battery", "ac"])
        displayPopup.addItems(withTitles: ["Any display", "builtin", "external"])
        privacyPopup.addItems(withTitles: ["Any privacy", "true", "false"])
        let popupTarget = ClosureTarget { [weak self] in self?.commitEdit() }
        targets.append(popupTarget)
        for popup in [powerPopup, displayPopup, privacyPopup] {
            popup.target = popupTarget
            popup.action = #selector(ClosureTarget.fire)
            popup.widthAnchor.constraint(equalToConstant: 160).isActive = true
        }
        for field in [appField, hideField, showField] {
            field.font = .systemFont(ofSize: 12)
            field.widthAnchor.constraint(equalToConstant: 220).isActive = true
            let delegate = TextChangeTarget { [weak self] _ in self?.commitEdit() }
            targets.append(delegate)
            field.delegate = delegate
        }
        appField.placeholderString = "bundle id (any)"
        hideField.placeholderString = "comma separated module names"
        showField.placeholderString = "comma separated module names"

        detailLabel.font = .boldSystemFont(ofSize: 12)
        addFullWidth(detailLabel)
        addRow(title: "Power", control: powerPopup)
        addRow(title: "Display", control: displayPopup)
        addRow(title: "Front app", control: appField)
        addRow(title: "Privacy", control: privacyPopup)
        addRow(title: "Hide", control: hideField)
        addRow(title: "Show", control: showField)
        refreshFromModel()
        finishLayout()
    }

    @objc private func privacyToggled() {
        model?.setPrivacyAuto(privacyCheck.state == .on)
    }

    private func commitEdit() {
        guard !updatingControls, editingEnabled, let model, selectedIndex >= 0, selectedIndex < model.rules.count else { return }
        var rule = model.rules[selectedIndex]
        rule.when.power = powerPopup.indexOfSelectedItem > 0 ? powerPopup.titleOfSelectedItem : nil
        rule.when.display = displayPopup.indexOfSelectedItem > 0 ? displayPopup.titleOfSelectedItem : nil
        let app = appField.stringValue.trimmingCharacters(in: .whitespaces)
        rule.when.app = app.isEmpty ? nil : app
        switch privacyPopup.indexOfSelectedItem {
        case 1: rule.when.privacy = true
        case 2: rule.when.privacy = false
        default: rule.when.privacy = nil
        }
        rule.hide = parseModules(hideField.stringValue)
        rule.show = parseModules(showField.stringValue)
        model.updateRule(at: selectedIndex, rule)
    }

    private func parseModules(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { ModuleNames.all.contains($0) }
    }

    private func summary(for rule: ConfigRule) -> String {
        var conditions: [String] = []
        if let power = rule.when.power { conditions.append("power=\(power)") }
        if let display = rule.when.display { conditions.append("display=\(display)") }
        if let app = rule.when.app { conditions.append("app=\(app)") }
        if let privacy = rule.when.privacy { conditions.append("privacy=\(privacy ? "on" : "off")") }
        let whenText = conditions.isEmpty ? "always" : conditions.joined(separator: " & ")
        var actions: [String] = []
        if !rule.hide.isEmpty { actions.append("hide [\(rule.hide.joined(separator: ", "))]") }
        if !rule.show.isEmpty { actions.append("show [\(rule.show.joined(separator: ", "))]") }
        return "\(whenText) -> \(actions.isEmpty ? "no-op" : actions.joined(separator: "; "))"
    }

    override func refreshFromModel() {
        guard let model else { return }
        updatingControls = true
        privacyCheck.state = model.privacy.auto ? .on : .off
        if selectedIndex >= model.rules.count { selectedIndex = model.rules.count - 1 }
        table.reloadData()
        if selectedIndex >= 0, selectedIndex < model.rules.count {
            table.selectRowIndexes(IndexSet(integer: selectedIndex), byExtendingSelection: false)
        }
        populateDetail(from: model)
        updatingControls = false
        updateEnabledState()
        needsLayout = true
    }

    private func populateDetail(from model: SettingsConfigModel) {
        guard selectedIndex >= 0, selectedIndex < model.rules.count else {
            detailLabel.stringValue = "Select a rule to edit it, or add one."
            for control in [powerPopup, displayPopup, privacyPopup, appField, hideField, showField] as [NSControl] {
                control.isEnabled = false
            }
            if powerPopup.numberOfItems > 0 { powerPopup.selectItem(at: 0) }
            if displayPopup.numberOfItems > 0 { displayPopup.selectItem(at: 0) }
            if privacyPopup.numberOfItems > 0 { privacyPopup.selectItem(at: 0) }
            appField.stringValue = ""
            hideField.stringValue = ""
            showField.stringValue = ""
            return
        }
        let rule = model.rules[selectedIndex]
        detailLabel.stringValue = "Rule \(selectedIndex + 1)"
        select(powerPopup, value: rule.when.power)
        select(displayPopup, value: rule.when.display)
        switch rule.when.privacy {
        case .some(true): privacyPopup.selectItem(at: 1)
        case .some(false): privacyPopup.selectItem(at: 2)
        case .none: privacyPopup.selectItem(at: 0)
        }
        if appField.currentEditor() == nil { appField.stringValue = rule.when.app ?? "" }
        if hideField.currentEditor() == nil { hideField.stringValue = rule.hide.joined(separator: ", ") }
        if showField.currentEditor() == nil { showField.stringValue = rule.show.joined(separator: ", ") }
    }

    private func select(_ popup: NSPopUpButton, value: String?) {
        if let value, let index = popup.itemTitles.firstIndex(of: value) {
            popup.selectItem(at: index)
        } else {
            popup.selectItem(at: 0)
        }
    }

    private func updateEnabledState() {
        let hasRule = selectedIndex >= 0 && selectedIndex < (model?.rules.count ?? 0)
        let enabled = editingEnabled && hasRule
        for control in [powerPopup, displayPopup, privacyPopup, appField, hideField, showField] as [NSControl] {
            control.isEnabled = enabled
        }
        privacyCheck.isEnabled = editingEnabled
        addButton.isEnabled = editingEnabled
        removeButton.isEnabled = enabled
    }

    override func setEditingEnabled(_ enabled: Bool) {
        editingEnabled = enabled
        super.setEditingEnabled(enabled)
        updateEnabledState()
    }

    // MARK: - NSTableView

    func numberOfRows(in tableView: NSTableView) -> Int {
        model?.rules.count ?? 0
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let model, row >= 0, row < model.rules.count else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("ruleCell")
        let field: NSTextField
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField {
            field = reused
        } else {
            field = NSTextField(labelWithString: "")
            field.identifier = identifier
            field.font = .systemFont(ofSize: 11)
            field.lineBreakMode = .byTruncatingTail
        }
        field.stringValue = summary(for: model.rules[row])
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !updatingControls, let model else { return }
        selectedIndex = table.selectedRow
        updatingControls = true
        populateDetail(from: model)
        updatingControls = false
        updateEnabledState()
    }
}
