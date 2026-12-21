import AppKit
import Foundation

/// Rules: privacy mode, then `[[rules]]` as sentences ("On battery" → "Hides CPU, Memory"),
/// each with Edit and ×. Edit opens the rule's own card below the list.
@MainActor
final class SettingsRulesPage: SettingsPage {
    private weak var model: SettingsConfigModel?
    private let privacySwitch = NSSwitch()
    private var rulesCard: SettingsCard?
    private var editorCard: SettingsCard?
    private var editorLabel: NSTextField?
    private var editing: Int?
    private var updating = false

    private let power = NSPopUpButton(frame: .zero, pullsDown: false)
    private let display = NSPopUpButton(frame: .zero, pullsDown: false)
    private let privacy = NSPopUpButton(frame: .zero, pullsDown: false)
    private let app = NSTextField(string: "")
    private let hide = NSTextField(string: "")
    private let show = NSTextField(string: "")

    private static let powers: [(String?, String)] = [(nil, "Any"), ("battery", "On battery"), ("ac", "Plugged in")]
    private static let displays: [(String?, String)] = [(nil, "Any"), ("builtin", "Built-in"), ("external", "External")]
    private static let privacies: [(Bool?, String)] = [(nil, "Any"), (true, "On"), (false, "Off")]

    init(model: SettingsConfigModel) {
        self.model = model
        super.init(model: model, title: "Rules")

        privacySwitch.controlSize = .small
        let privacyTarget = ClosureTarget { [weak self] in self?.setPrivacy() }
        binder.retain(privacyTarget)
        privacySwitch.target = privacyTarget
        privacySwitch.action = #selector(ClosureTarget.fire)
        addSection("Privacy", rows: [
            SettingsRow("Privacy mode", description: "Hides the song, app names and workspace app icons", control: privacySwitch),
        ])
        addCaption("Also in the bar's right-click menu. For a keyboard shortcut, bind “rebar privacy toggle” to a key.")

        rulesCard = addSection("Rules", rows: [])
        addCaption("Rules show or hide modules when every condition matches. Later rules win.")
        buildEditor()
        binder.onRefresh { [weak self] in self?.reload() }
        readPrivacy()
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - Privacy

    private func readPrivacy() {
        Task { @MainActor [weak self] in
            let reply = await Task.detached { ControlSocketClient.send(.privacy(.status), timeout: 0.5) }.value
            guard let self else { return }
            if case .success(let value) = reply { self.privacySwitch.state = value.payload == "on" ? .on : .off }
            self.privacySwitch.isEnabled = (try? reply.get()) != nil
        }
    }

    private func setPrivacy() {
        let action: PrivacyAction = privacySwitch.state == .on ? .on : .off
        Task.detached { _ = ControlSocketClient.send(.privacy(action), timeout: 0.5) }
    }

    // MARK: - Rule list

    private func reload() {
        guard let model else { return }
        var rows: [NSView] = model.rules.enumerated().map { index, rule in
            let actions = SettingsControlGroup([
                binder.button("Edit") { [weak self] in self?.edit(index) },
                binder.button("Remove") { [weak self] in self?.remove(index) },
            ])
            return SettingsRow(Self.condition(rule), description: Self.effect(rule), control: actions)
        }
        rows.append(SettingsRow(
            model.rules.isEmpty ? "No rules yet" : "",
            control: binder.button("Add rule") { [weak self] in self?.addRule() }
        ))
        rulesCard?.setRows(rows)
        if let editing, editing >= model.rules.count { self.editing = nil }
        fillEditor()
        relayout()
    }

    private func addRule() {
        guard let model else { return }
        model.addRule()
        edit(model.rules.count - 1)
    }

    private func remove(_ index: Int) {
        guard let model, model.rules.indices.contains(index) else { return }
        model.removeRule(at: index)
        if editing == index { editing = nil }
        reload()
    }

    private func edit(_ index: Int) {
        editing = index
        reload()
    }

    static func condition(_ rule: ConfigRule) -> String {
        var parts: [String] = []
        if let power = rule.when.power { parts.append(power == "battery" ? "On battery" : "Plugged in") }
        if let display = rule.when.display { parts.append(display == "builtin" ? "on the built-in display" : "on an external display") }
        if let app = rule.when.app { parts.append("while \(app) is in front") }
        if let privacy = rule.when.privacy { parts.append(privacy ? "in privacy mode" : "outside privacy mode") }
        guard let first = parts.first else { return "Always" }
        let sentence = ([first] + parts.dropFirst()).joined(separator: ", ")
        return sentence.prefix(1).uppercased() + sentence.dropFirst()
    }

    static func effect(_ rule: ConfigRule) -> String {
        var parts: [String] = []
        if !rule.hide.isEmpty { parts.append("Hides " + rule.hide.map(SettingsModuleCatalog.title).joined(separator: ", ")) }
        if !rule.show.isEmpty { parts.append("Shows " + rule.show.map(SettingsModuleCatalog.title).joined(separator: ", ")) }
        return parts.isEmpty ? "Does nothing yet" : parts.joined(separator: "; ")
    }

    // MARK: - Editor

    private func buildEditor() {
        for (popup, titles) in [(power, Self.powers.map(\.1)), (display, Self.displays.map(\.1)), (privacy, Self.privacies.map(\.1))] {
            popup.addItems(withTitles: titles)
            SettingsControlSize.fix(popup, width: SettingsMetrics.popupW, height: 24)
            let target = ClosureTarget { [weak self] in self?.commit() }
            binder.retain(target)
            popup.target = target
            popup.action = #selector(ClosureTarget.fire)
        }
        for field in [app, hide, show] {
            field.font = SettingsType.row
            SettingsControlSize.fix(field, width: SettingsMetrics.textFieldW, height: 22)
            let delegate = TextChangeTarget { [weak self] _ in self?.commit() }
            binder.retain(delegate)
            field.delegate = delegate
        }
        app.placeholderString = "Any app (bundle id)"
        hide.placeholderString = "cpu, ram"
        show.placeholderString = "none"
        editorCard = addSection("Edit rule", rows: [
            SettingsRow("Power", control: power),
            SettingsRow("Display", control: display),
            SettingsRow("Front app", control: app),
            SettingsRow("Privacy mode", control: privacy),
            SettingsRow("Hide", description: "Module names, comma separated", control: hide),
            SettingsRow("Show", description: "Module names, comma separated", control: show),
        ])
    }

    private func fillEditor() {
        guard let model, let editing, model.rules.indices.contains(editing) else {
            editorCard?.isHidden = true
            setEditorLabelHidden(true)
            return
        }
        editorCard?.isHidden = false
        setEditorLabelHidden(false)
        updating = true
        let rule = model.rules[editing]
        power.selectItem(at: Self.powers.firstIndex { $0.0 == rule.when.power } ?? 0)
        display.selectItem(at: Self.displays.firstIndex { $0.0 == rule.when.display } ?? 0)
        privacy.selectItem(at: Self.privacies.firstIndex { $0.0 == rule.when.privacy } ?? 0)
        if app.currentEditor() == nil { app.stringValue = rule.when.app ?? "" }
        if hide.currentEditor() == nil { hide.stringValue = rule.hide.joined(separator: ", ") }
        if show.currentEditor() == nil { show.stringValue = rule.show.joined(separator: ", ") }
        updating = false
    }

    /// The "Edit rule" section label sits just above the editor card.
    private func setEditorLabelHidden(_ hidden: Bool) {
        guard let card = editorCard, let superview = card.superview else { return }
        let label = superview.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == "Edit rule" }
        label?.isHidden = hidden
    }

    private func commit() {
        guard !updating, let model, let editing, model.rules.indices.contains(editing) else { return }
        var rule = model.rules[editing]
        rule.when.power = Self.powers[max(0, power.indexOfSelectedItem)].0
        rule.when.display = Self.displays[max(0, display.indexOfSelectedItem)].0
        rule.when.privacy = Self.privacies[max(0, privacy.indexOfSelectedItem)].0
        let appText = app.stringValue.trimmingCharacters(in: .whitespaces)
        rule.when.app = appText.isEmpty ? nil : appText
        rule.hide = Self.modules(hide.stringValue)
        rule.show = Self.modules(show.stringValue)
        model.updateRule(at: editing, rule)
    }

    private static func modules(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { ModuleNames.all.contains($0) || ModuleNames.isCustom($0) }
    }
}
