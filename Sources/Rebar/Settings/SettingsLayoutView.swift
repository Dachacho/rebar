import AppKit
import Foundation

/// Layout section: three lists (left / center / right) with drag reorder and
/// drag between lists, plus add-from-unused and remove.
@MainActor
final class SettingsLayoutView: NSView, NSTableViewDataSource, NSTableViewDelegate, SettingsSectionControl {
    private weak var model: SettingsConfigModel?
    private let sectionNames = ["Left", "Center", "Right"]
    private var tables: [NSTableView] = []
    private var scrolls: [NSScrollView] = []
    private var labels: [NSTextField] = []
    private let unusedPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let targetSectionPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let addButton = NSButton(title: "Add", target: nil, action: nil)
    private let removeButton = NSButton(title: "Remove selected", target: nil, action: nil)
    private var targets: [AnyObject] = []
    private var sections: [[LayoutSlot]] = [[], [], []]
    private var activeSection = 0
    private var editingEnabled = true

    private static let dragType = NSPasteboard.PasteboardType("com.rebar.settings.layout-row")

    override var isFlipped: Bool { true }

    init(model: SettingsConfigModel) {
        self.model = model
        super.init(frame: .zero)
        for index in 0..<3 {
            let label = NSTextField(labelWithString: sectionNames[index])
            label.font = .boldSystemFont(ofSize: 12)
            addSubview(label)
            labels.append(label)

            let scroll = NSScrollView()
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.borderType = .bezelBorder
            scroll.drawsBackground = false
            let table = NSTableView()
            table.tag = index
            table.headerView = nil
            table.rowHeight = 22
            table.allowsMultipleSelection = false
            table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("module"))
            column.resizingMask = .autoresizingMask
            table.addTableColumn(column)
            table.dataSource = self
            table.delegate = self
            table.registerForDraggedTypes([Self.dragType])
            table.setDraggingSourceOperationMask(.move, forLocal: true)
            scroll.documentView = table
            addSubview(scroll)
            scrolls.append(scroll)
            tables.append(table)
        }

        targetSectionPopup.addItems(withTitles: sectionNames)
        addButton.bezelStyle = .rounded
        removeButton.bezelStyle = .rounded
        let addTarget = ClosureTarget { [weak self] in
            self?.addUnused()
        }
        let removeTarget = ClosureTarget { [weak self] in
            self?.removeSelected()
        }
        targets.append(addTarget)
        targets.append(removeTarget)
        addButton.target = addTarget
        addButton.action = #selector(ClosureTarget.fire)
        removeButton.target = removeTarget
        removeButton.action = #selector(ClosureTarget.fire)
        addSubview(unusedPopup)
        addSubview(targetSectionPopup)
        addSubview(addButton)
        addSubview(removeButton)
        refreshFromModel()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layout() {
        super.layout()
        let width = bounds.width - 48
        let x: CGFloat = 24
        var y: CGFloat = 16
        for index in 0..<3 {
            labels[index].frame = NSRect(x: x, y: y, width: width, height: 18)
            y += 20
            scrolls[index].frame = NSRect(x: x, y: y, width: width, height: 86)
            tables[index].frame.size.width = max(200, width - 2)
            y += 94
        }
        y += 8
        unusedPopup.frame = NSRect(x: x, y: y, width: 150, height: 26)
        targetSectionPopup.frame = NSRect(x: x + 158, y: y, width: 90, height: 26)
        addButton.frame = NSRect(x: x + 256, y: y, width: 60, height: 26)
        removeButton.frame = NSRect(x: x + 324, y: y, width: 130, height: 26)
    }

    // MARK: - Model sync

    func refreshFromModel() {
        guard let model else { return }
        let layout = model.config.layout
        sections = [layout.left, layout.center, layout.right]
        for table in tables { table.reloadData() }
        rebuildUnused()
        updateButtons()
        needsLayout = true
    }

    func setEditingEnabled(_ enabled: Bool) {
        editingEnabled = enabled
        SettingsControlState.setEnabled(enabled, in: self)
        updateButtons()
    }

    private var usedNames: Set<String> {
        Set(sections.flatMap { $0.flatMap { $0.names } })
    }

    private var unusedNames: [String] {
        ModuleNames.all.filter { !usedNames.contains($0) }
    }

    private func rebuildUnused() {
        let previous = unusedPopup.selectedItem?.title
        let unused = unusedNames
        unusedPopup.removeAllItems()
        unusedPopup.addItems(withTitles: unused.isEmpty ? ["No unused modules"] : unused)
        if let previous, unused.contains(previous) { unusedPopup.selectItem(withTitle: previous) }
        unusedPopup.isEnabled = editingEnabled && !unused.isEmpty
    }

    private func updateButtons() {
        addButton.isEnabled = editingEnabled && !unusedNames.isEmpty
        let table = tables[activeSection]
        removeButton.isEnabled = editingEnabled && table.selectedRow >= 0 && table.selectedRow < sections[activeSection].count
    }

    private func string(for slot: LayoutSlot) -> String {
        switch slot {
        case .module(let name): name
        case .group(let names): names.joined(separator: " + ")
        }
    }

    private func addUnused() {
        guard editingEnabled, self.model != nil, let name = unusedPopup.selectedItem?.title, unusedNames.contains(name) else { return }
        let section = max(0, min(2, targetSectionPopup.indexOfSelectedItem))
        var updated = sections[section]
        updated.append(.module(name))
        apply(section: section, slots: updated)
    }

    private func removeSelected() {
        guard editingEnabled else { return }
        let table = tables[activeSection]
        let row = table.selectedRow
        guard row >= 0, row < sections[activeSection].count else { return }
        var updated = sections[activeSection]
        updated.remove(at: row)
        apply(section: activeSection, slots: updated)
    }

    private func apply(section: Int, slots: [LayoutSlot]) {
        guard let model else { return }
        sections[section] = slots
        model.setLayout(section: ["left", "center", "right"][section], slots: slots)
        refreshFromModel()
    }

    // MARK: - NSTableViewDataSource

    func numberOfRows(in tableView: NSTableView) -> Int {
        let index = max(0, min(2, tableView.tag))
        return sections[index].count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let index = max(0, min(2, tableView.tag))
        guard row >= 0, row < sections[index].count else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("layoutCell")
        let field: NSTextField
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField {
            field = reused
        } else {
            field = NSTextField(labelWithString: "")
            field.identifier = identifier
            field.font = .systemFont(ofSize: 12)
            field.lineBreakMode = .byTruncatingTail
        }
        field.stringValue = string(for: sections[index][row])
        return field
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard editingEnabled else { return nil }
        let index = max(0, min(2, tableView.tag))
        let item = NSPasteboardItem()
        item.setString("\(index):\(row)", forType: Self.dragType)
        return item
    }

    func tableView(
        _ tableView: NSTableView, validateDrop info: NSDraggingInfo,
        proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard editingEnabled else { return [] }
        if dropOperation == .on { tableView.setDropRow(row, dropOperation: .above) }
        return info.draggingPasteboard.string(forType: Self.dragType) != nil ? .move : []
    }

    func tableView(
        _ tableView: NSTableView, acceptDrop info: NSDraggingInfo,
        row: Int, dropOperation: NSTableView.DropOperation
    ) -> Bool {
        guard editingEnabled,
              let payload = info.draggingPasteboard.string(forType: Self.dragType) else { return false }
        let parts = payload.split(separator: ":")
        guard parts.count == 2, let sourceSection = Int(parts[0]), let sourceRow = Int(parts[1]),
              sourceSection >= 0, sourceSection < 3, sourceRow >= 0, sourceRow < sections[sourceSection].count else {
            return false
        }
        let targetSection = max(0, min(2, tableView.tag))
        let moved = sections[sourceSection][sourceRow]
        var targetRow = max(0, min(sections[targetSection].count, row))
        var updated = sections
        updated[sourceSection].remove(at: sourceRow)
        if sourceSection == targetSection, sourceRow < targetRow { targetRow -= 1 }
        targetRow = max(0, min(updated[targetSection].count, targetRow))
        updated[targetSection].insert(moved, at: targetRow)
        sections = updated
        applyAllSections()
        return true
    }

    private func applyAllSections() {
        guard let model else { return }
        model.setLayoutAll(left: sections[0], center: sections[1], right: sections[2])
        refreshFromModel()
    }

    // MARK: - NSTableViewDelegate

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let table = notification.object as? NSTableView else { return }
        activeSection = max(0, min(2, table.tag))
        updateButtons()
    }
}
