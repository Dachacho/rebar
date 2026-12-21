import AppKit
import Foundation

/// Builds form rows from `ConfigSchema` keys: toggles for booleans, steppers
/// with ranges for numbers, pop-ups for enums, text fields for strings/formats.
@MainActor
final class SettingsFormBuilder {
    private weak var model: SettingsConfigModel?
    private var targets: [AnyObject] = []
    private var refreshers: [() -> Void] = []

    init(model: SettingsConfigModel) {
        self.model = model
    }

    func clear() {
        targets.removeAll()
        refreshers.removeAll()
    }

    func refresh() {
        for refresher in refreshers { refresher() }
    }

    /// Builds a row for one key, or nil for keys handled by a custom view (layout/theme).
    func makeRow(for key: ConfigKeySchema, title: String? = nil) -> NSView? {
        let label = title ?? Self.title(for: key)
        switch key.kind {
        case .bool:
            return makeBoolRow(key, label: label)
        case .int, .double:
            return makeStepperRow(key, label: label)
        case .enumeration:
            return makeEnumRow(key, label: label)
        case .string:
            return makeTextRow(key, label: label)
        case .stringArray:
            return makeArrayRow(key, label: label)
        case .color:
            return makeColorRow(key, label: label)
        case .layout, .boolOrString, .boolOrEnumeration:
            return nil
        }
    }

    static func title(for key: ConfigKeySchema) -> String {
        let raw = key.key.replacingOccurrences(of: "_", with: " ")
        guard let first = raw.first else { return raw }
        return String(first).uppercased() + raw.dropFirst()
    }

    // MARK: - Rows

    private func makeBoolRow(_ key: ConfigKeySchema, label: String) -> NSView {
        let checkbox = NSButton(checkboxWithTitle: label, target: nil, action: nil)
        let target = ClosureTarget { [weak self, weak checkbox] in
            guard let self, let checkbox else { return }
            self.model?.setBool(key.path, value: checkbox.state == .on)
        }
        targets.append(target)
        checkbox.target = target
        checkbox.action = #selector(ClosureTarget.fire)
        refreshers.append { [weak self, weak checkbox] in
            guard let self, let checkbox else { return }
            let current: Bool
            if case .bool(let flag)? = self.model?.value(for: key) { current = flag } else { current = false }
            let state: NSControl.StateValue = current ? .on : .off
            if checkbox.state != state { checkbox.state = state }
        }
        refreshers.last?()
        return checkbox
    }

    private func makeStepperRow(_ key: ConfigKeySchema, label: String) -> NSView {
        let range = key.range ?? SchemaRange(min: 0, max: 1000, step: 1)
        let stepper = NSStepper()
        stepper.minValue = range.min ?? 0
        stepper.maxValue = range.max ?? 1000
        stepper.increment = range.step
        stepper.valueWraps = false
        stepper.autorepeat = true
        let valueLabel = NSTextField(labelWithString: "")
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        valueLabel.alignment = .right
        valueLabel.widthAnchor.constraint(equalToConstant: 54).isActive = true
        let target = ClosureTarget { [weak self, weak stepper, weak valueLabel] in
            guard let self, let stepper, let valueLabel else { return }
            let value = stepper.doubleValue
            valueLabel.stringValue = Self.format(value, isInteger: key.kind == .int)
            if key.kind == .int {
                self.model?.setInt(key.path, value: Int(value.rounded()))
            } else {
                self.model?.setDouble(key.path, value: value)
            }
        }
        targets.append(target)
        stepper.target = target
        stepper.action = #selector(ClosureTarget.fire)
        let container = NSStackView(views: [valueLabel, stepper])
        container.orientation = .horizontal
        container.spacing = 6
        let row = NSStackView(views: [Self.rowLabel(label), container])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        refreshers.append { [weak self, weak stepper, weak valueLabel] in
            guard let self, let stepper, let valueLabel else { return }
            let current: Double
            switch self.model?.value(for: key) {
            case .int(let intValue)?: current = Double(intValue)
            case .double(let doubleValue)?: current = doubleValue
            case .string(let text)?: current = Double(text) ?? stepper.minValue
            default: current = key.defaultValue.map(Self.number(from:)) ?? stepper.minValue
            }
            stepper.doubleValue = current
            valueLabel.stringValue = Self.format(current, isInteger: key.kind == .int)
        }
        refreshers.last?()
        return row
    }

    private func makeEnumRow(_ key: ConfigKeySchema, label: String) -> NSView {
        let values = key.enumValues ?? []
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: values)
        popup.widthAnchor.constraint(equalToConstant: 200).isActive = true
        let target = ClosureTarget { [weak self, weak popup] in
            guard let self, let popup, let title = popup.selectedItem?.title else { return }
            self.model?.setSchema(key.path, value: .string(title))
        }
        targets.append(target)
        popup.target = target
        popup.action = #selector(ClosureTarget.fire)
        let row = NSStackView(views: [Self.rowLabel(label), popup])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        refreshers.append { [weak self, weak popup] in
            guard let self, let popup else { return }
            let current: String
            if case .string(let text)? = self.model?.value(for: key) { current = text } else { current = "" }
            if popup.indexOfSelectedItem != values.firstIndex(of: current) {
                popup.selectItem(withTitle: current)
            }
        }
        refreshers.last?()
        return row
    }

    private func makeTextRow(_ key: ConfigKeySchema, label: String) -> NSView {
        let field = NSTextField(string: "")
        field.font = .systemFont(ofSize: 13)
        field.widthAnchor.constraint(equalToConstant: 240).isActive = true
        let delegate = TextChangeTarget { [weak self] text in
            self?.model?.setString(key.path, value: text)
        }
        targets.append(delegate)
        field.delegate = delegate
        let row = NSStackView(views: [Self.rowLabel(label), field])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        refreshers.append { [weak self, weak field] in
            guard let self, let field, field.currentEditor() == nil else { return }
            let current: String
            if case .string(let text)? = self.model?.value(for: key) { current = text } else { current = "" }
            if field.stringValue != current { field.stringValue = current }
        }
        refreshers.last?()
        return row
    }

    private func makeArrayRow(_ key: ConfigKeySchema, label: String) -> NSView {
        let field = NSTextField(string: "")
        field.font = .systemFont(ofSize: 13)
        field.widthAnchor.constraint(equalToConstant: 240).isActive = true
        field.placeholderString = "comma separated"
        let delegate = TextChangeTarget { [weak self] text in
            let items = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            self?.model?.setStringArray(key.path, values: items)
        }
        targets.append(delegate)
        field.delegate = delegate
        let row = NSStackView(views: [Self.rowLabel(label), field])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        refreshers.append { [weak self, weak field] in
            guard let self, let field, field.currentEditor() == nil else { return }
            let current: String
            if case .stringArray(let items)? = self.model?.value(for: key) {
                current = items.joined(separator: ", ")
            } else {
                current = ""
            }
            if field.stringValue != current { field.stringValue = current }
        }
        refreshers.last?()
        return row
    }

    private func makeColorRow(_ key: ConfigKeySchema, label: String) -> NSView {
        let field = NSTextField(string: "")
        field.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        field.widthAnchor.constraint(equalToConstant: 240).isActive = true
        field.placeholderString = "#RRGGBB or { dark, light }"
        let target = ClosureTarget { [weak self, weak field] in
            guard let self, let field else { return }
            let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                self.model?.removeKey(key.path)
                return
            }
            let raw: String
            if trimmed.hasPrefix("#") {
                raw = TOMLScalar.string(trimmed)
            } else if trimmed.hasPrefix("{") || trimmed.hasPrefix("\"") || trimmed.hasPrefix("'") {
                raw = trimmed
            } else {
                raw = TOMLScalar.string(trimmed)
            }
            self.model?.setRaw(key.path, rawValue: raw)
        }
        targets.append(target)
        field.target = target
        field.action = #selector(ClosureTarget.fire)
        let row = NSStackView(views: [Self.rowLabel(label), field])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        refreshers.append { [weak self, weak field] in
            guard let self, let field, field.currentEditor() == nil else { return }
            let text = self.model?.rawValueText(for: key.path) ?? ""
            if field.stringValue != text { field.stringValue = text }
        }
        refreshers.last?()
        return row
    }

    private static func rowLabel(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13)
        label.textColor = .labelColor
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 180).isActive = true
        return label
    }

    private static func format(_ value: Double, isInteger: Bool) -> String {
        if isInteger { return String(Int(value.rounded())) }
        if value == value.rounded(), abs(value) < 1e15 { return String(Int(value)) }
        return String(format: "%.1f", value)
    }

    private static func number(from value: SchemaValue) -> Double {
        switch value {
        case .int(let number): Double(number)
        case .double(let number): number
        default: 0
        }
    }
}
