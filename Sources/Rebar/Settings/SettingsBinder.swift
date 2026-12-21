import AppKit
import Foundation

/// Binds native controls to config keys through `SettingsConfigModel`. Each factory returns
/// a control showing the key's value (or its default) and writing edits back; `refresh()`
/// re-reads every bound control after a hand edit. Labels are words, never raw config values.
@MainActor
final class SettingsBinder {
    private weak var model: SettingsConfigModel?
    private var targets: [AnyObject] = []
    private var refreshers: [() -> Void] = []

    init(model: SettingsConfigModel) {
        self.model = model
    }

    func refresh() {
        refreshers.forEach { $0() }
    }

    /// Keeps a target or delegate alive as long as the page.
    func retain(_ object: AnyObject) {
        targets.append(object)
    }

    func onRefresh(_ body: @escaping () -> Void) {
        refreshers.append(body)
        body()
    }

    // MARK: - Factories

    /// A switch. `inverted` shows on when the key is false (e.g. `hidden`).
    func toggle(_ path: [String], inverted: Bool = false) -> NSSwitch {
        let control = NSSwitch()
        control.controlSize = .small
        let target = ClosureTarget { [weak self, weak control] in
            guard let control else { return }
            let isOn = control.state == .on
            self?.model?.setBool(path, value: inverted ? !isOn : isOn)
        }
        wire(control, target)
        onRefresh { [weak self, weak control] in
            guard let self, let control else { return }
            let isOn = self.bool(path) != inverted
            control.state = isOn ? .on : .off
        }
        return control
    }

    /// Exclusive choices as a segmented control (2–3 short options) or a pop-up.
    func choice(_ path: [String], _ options: [(value: String, label: String)], segmented: Bool) -> NSControl {
        let write: (Int) -> Void = { [weak self] index in
            guard options.indices.contains(index) else { return }
            self?.model?.setSchema(path, value: .string(options[index].value))
        }
        let control: NSControl
        if segmented {
            let segments = NSSegmentedControl(
                labels: options.map(\.label), trackingMode: .selectOne, target: nil, action: nil
            )
            segments.segmentStyle = .rounded
            let target = ClosureTarget { [weak segments] in
                guard let segments else { return }
                write(segments.selectedSegment)
            }
            wire(segments, target)
            control = segments
        } else {
            let popup = NSPopUpButton(frame: .zero, pullsDown: false)
            popup.addItems(withTitles: options.map(\.label))
            let target = ClosureTarget { [weak popup] in
                guard let popup else { return }
                write(popup.indexOfSelectedItem)
            }
            wire(popup, target)
            SettingsControlSize.fix(popup, width: SettingsMetrics.popupW, height: 24)
            control = popup
        }
        onRefresh { [weak self, weak control] in
            guard let self, let control else { return }
            let current = self.string(path)
            let index = options.firstIndex { $0.value == current } ?? -1
            if let segments = control as? NSSegmentedControl {
                segments.selectedSegment = index
            } else if let popup = control as? NSPopUpButton, index >= 0 {
                popup.selectItem(at: index)
            }
        }
        return control
    }

    /// A number: an editable field with tabular digits, a stepper and an optional unit.
    func number(_ path: [String], unit: String? = nil, min: Double? = nil, max: Double? = nil, step: Double = 1) -> NSView {
        let key = SettingsSchema.key(at: path)
        let isInteger = key?.kind == .int
        let lower = min ?? key?.range?.min ?? 0
        let upper = max ?? key?.range?.max ?? 1000

        let field = NSTextField(string: "")
        field.font = SettingsType.tabular
        field.alignment = .right
        SettingsControlSize.fix(field, width: SettingsMetrics.numberFieldW, height: 22)
        let stepper = NSStepper()
        stepper.minValue = lower
        stepper.maxValue = upper
        stepper.increment = step
        stepper.valueWraps = false
        stepper.autorepeat = true
        stepper.controlSize = .small

        let commit: (Double) -> Void = { [weak self, weak field, weak stepper] raw in
            let value = Swift.min(upper, Swift.max(lower, raw))
            field?.stringValue = Self.format(value, isInteger: isInteger)
            stepper?.doubleValue = value
            if isInteger {
                self?.model?.setInt(path, value: Int(value.rounded()))
            } else {
                self?.model?.setDouble(path, value: value)
            }
        }
        let stepTarget = ClosureTarget { [weak stepper] in
            guard let stepper else { return }
            commit(stepper.doubleValue)
        }
        wire(stepper, stepTarget)
        let fieldTarget = ClosureTarget { [weak field] in
            guard let field, let value = Double(field.stringValue.trimmingCharacters(in: .whitespaces)) else { return }
            commit(value)
        }
        wire(field, fieldTarget)

        var items: [NSView] = [field, stepper]
        if let unit {
            let label = SettingsType.label(unit, font: SettingsType.description, color: SettingsPalette.muted)
            items.insert(label, at: 1)
        }
        onRefresh { [weak self, weak field, weak stepper] in
            guard let self, let field, let stepper, field.currentEditor() == nil else { return }
            let value = self.double(path) ?? lower
            field.stringValue = Self.format(value, isInteger: isInteger)
            stepper.doubleValue = value
        }
        return SettingsControlGroup(items)
    }

    /// Free text, written while typing (the model debounces the write).
    func text(_ path: [String], placeholder: String? = nil, width: CGFloat = SettingsMetrics.textFieldW) -> NSTextField {
        let field = NSTextField(string: "")
        field.font = SettingsType.row
        field.placeholderString = placeholder
        SettingsControlSize.fix(field, width: width, height: 22)
        let delegate = TextChangeTarget { [weak self] text in
            self?.model?.setString(path, value: text)
        }
        retain(delegate)
        field.delegate = delegate
        onRefresh { [weak self, weak field] in
            guard let self, let field, field.currentEditor() == nil else { return }
            field.stringValue = self.string(path) ?? ""
        }
        return field
    }

    /// A list of words, shown and typed comma-separated.
    func list(_ path: [String], placeholder: String? = nil) -> NSTextField {
        let field = NSTextField(string: "")
        field.font = SettingsType.row
        field.placeholderString = placeholder
        SettingsControlSize.fix(field, width: SettingsMetrics.textFieldW, height: 22)
        let delegate = TextChangeTarget { [weak self] text in
            let items = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            self?.model?.setStringArray(path, values: items)
        }
        retain(delegate)
        field.delegate = delegate
        onRefresh { [weak self, weak field] in
            guard let self, let field, field.currentEditor() == nil else { return }
            if case .stringArray(let items)? = self.value(path) {
                field.stringValue = items.joined(separator: ", ")
            }
        }
        return field
    }

    /// A push button running `action`.
    func button(_ title: String, action: @escaping () -> Void) -> NSButton {
        let button = NSButton(title: title, target: nil, action: nil)
        button.bezelStyle = .rounded
        button.controlSize = .regular
        wire(button, ClosureTarget(action))
        return button
    }

    // MARK: - Values

    func value(_ path: [String]) -> SchemaValue? {
        guard let model, let key = SettingsSchema.key(at: path) else { return nil }
        return model.value(for: key)
    }

    private func bool(_ path: [String]) -> Bool {
        switch value(path) {
        case .bool(let flag)?: flag
        case .string(let text)?: !text.isEmpty
        default: false
        }
    }

    private func string(_ path: [String]) -> String? {
        if case .string(let text)? = value(path) { return text }
        return nil
    }

    private func double(_ path: [String]) -> Double? {
        switch value(path) {
        case .int(let number)?: Double(number)
        case .double(let number)?: number
        default: nil
        }
    }

    private func wire(_ control: NSControl, _ target: ClosureTarget) {
        retain(target)
        control.target = target
        control.action = #selector(ClosureTarget.fire)
    }

    static func format(_ value: Double, isInteger: Bool) -> String {
        if isInteger || value == value.rounded() { return String(Int(value.rounded())) }
        return String(format: "%.1f", value)
    }
}
