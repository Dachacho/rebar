import AppKit
import Foundation

/// Layout: a card per side (left, center, right). Drag a module to reorder it or move it to
/// another side, × removes it, "Add module…" adds one that is not in the bar.
@MainActor
final class SettingsLayoutPage: SettingsPage, NSTableViewDataSource, NSTableViewDelegate {
    private weak var model: SettingsConfigModel?
    private var sides: [[LayoutSlot]] = [[], [], []]
    private var tables: [NSTableView] = []
    private var lists: [SettingsLayoutList] = []
    private var addMenus: [NSPopUpButton] = []
    private var editingEnabled = true

    private static let sideKeys = ["left", "center", "right"]
    private static let sideTitles = ["Left", "Center", "Right"]
    private static let dragType = NSPasteboard.PasteboardType("com.rebar.settings.layout-row")
    static let listRowH: CGFloat = 40

    init(model: SettingsConfigModel) {
        self.model = model
        super.init(model: model, title: "Layout")
        for side in 0..<3 {
            let table = makeTable(side)
            let list = SettingsLayoutList(table: table)
            let add = NSPopUpButton(frame: .zero, pullsDown: true)
            add.tag = side
            SettingsControlSize.fix(add, width: 150, height: 24)
            tables.append(table)
            lists.append(list)
            addMenus.append(add)
            addSection(Self.sideTitles[side], rows: [list, SettingsRow("", control: add)])
        }
        addCaption("Drag modules to reorder them or move them to another side. Modules in one row of config.toml share a pill.")
        binder.onRefresh { [weak self] in self?.reload() }
    }

    required init?(coder: NSCoder) { nil }

    private func makeTable(_ side: Int) -> NSTableView {
        let table = NSTableView()
        table.tag = side
        table.headerView = nil
        table.rowHeight = Self.listRowH
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.gridStyleMask = []
        table.style = .plain
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("module"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.registerForDraggedTypes([Self.dragType])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.draggingDestinationFeedbackStyle = .gap
        return table
    }

    // MARK: - Model sync

    private func reload() {
        guard let model else { return }
        let layout = model.config.layout
        sides = [layout.left, layout.center, layout.right]
        for (side, table) in tables.enumerated() {
            table.reloadData()
            lists[side].count = sides[side].count
        }
        rebuildAddMenus()
        relayout()
    }

    private var unusedNames: [String] {
        let used = Set(sides.flatMap { $0.flatMap(\.names) })
        return ModuleNames.all.filter { !used.contains($0) }
    }

    private func rebuildAddMenus() {
        let unused = unusedNames
        for (side, menu) in addMenus.enumerated() {
            menu.removeAllItems()
            menu.addItem(withTitle: "Add module…")
            for name in unused {
                menu.addItem(withTitle: SettingsModuleCatalog.title(name))
                let item = menu.lastItem
                item?.representedObject = name
                item?.image = NSImage(systemSymbolName: SettingsModuleCatalog.symbol(name), accessibilityDescription: nil)
                let target = ClosureTarget { [weak self] in self?.add(name, to: side) }
                binder.retain(target)
                item?.target = target
                item?.action = #selector(ClosureTarget.fire)
            }
            menu.isEnabled = editingEnabled && !unused.isEmpty
        }
    }

    private func add(_ name: String, to side: Int) {
        guard editingEnabled else { return }
        var updated = sides
        updated[side].append(.module(name))
        apply(updated)
    }

    private func remove(side: Int, row: Int) {
        guard editingEnabled, sides[side].indices.contains(row) else { return }
        var updated = sides
        updated[side].remove(at: row)
        apply(updated)
    }

    private func apply(_ updated: [[LayoutSlot]]) {
        sides = updated
        model?.setLayoutAll(left: updated[0], center: updated[1], right: updated[2])
        reload()
    }

    override func setEditingEnabled(_ enabled: Bool) {
        editingEnabled = enabled
        super.setEditingEnabled(enabled)
        rebuildAddMenus()
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int {
        sides[max(0, min(2, tableView.tag))].count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let side = max(0, min(2, tableView.tag))
        guard sides[side].indices.contains(row) else { return nil }
        let names = sides[side][row].names
        let cell = SettingsLayoutCell(
            title: names.map(SettingsModuleCatalog.title).joined(separator: " + "),
            symbol: SettingsModuleCatalog.symbol(names.first ?? "")
        )
        cell.onRemove = { [weak self] in self?.remove(side: side, row: row) }
        cell.removeButton.isEnabled = editingEnabled
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = SettingsLayoutRowView()
        view.isLast = row == sides[max(0, min(2, tableView.tag))].count - 1
        return view
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard editingEnabled else { return nil }
        let item = NSPasteboardItem()
        item.setString("\(tableView.tag):\(row)", forType: Self.dragType)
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
        guard editingEnabled, let payload = info.draggingPasteboard.string(forType: Self.dragType) else { return false }
        let parts = payload.split(separator: ":")
        guard parts.count == 2, let source = Int(parts[0]), let sourceRow = Int(parts[1]),
              sides.indices.contains(source), sides[source].indices.contains(sourceRow) else { return false }
        let target = max(0, min(2, tableView.tag))
        var updated = sides
        let moved = updated[source].remove(at: sourceRow)
        var targetRow = max(0, min(sides[target].count, row))
        if source == target, sourceRow < targetRow { targetRow -= 1 }
        updated[target].insert(moved, at: max(0, min(updated[target].count, targetRow)))
        apply(updated)
        return true
    }
}

/// A side's module list inside its card; at least one row tall so an empty side takes drops.
@MainActor
final class SettingsLayoutList: NSView {
    let table: NSTableView
    private let empty = SettingsType.label("Drop modules here", font: SettingsType.description, color: SettingsPalette.faint)
    var count = 0 {
        didSet {
            empty.isHidden = count > 0
            frame.size.height = CGFloat(max(1, count)) * SettingsLayoutPage.listRowH
        }
    }

    override var isFlipped: Bool { true }

    init(table: NSTableView) {
        self.table = table
        super.init(frame: NSRect(x: 0, y: 0, width: 0, height: SettingsLayoutPage.listRowH))
        addSubview(table)
        addSubview(empty)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        table.frame = bounds
        table.tableColumns.first?.width = bounds.width
        empty.frame = NSRect(x: SettingsMetrics.rowPx, y: (bounds.height - 16) / 2, width: bounds.width - 32, height: 16)
    }
}

/// One module in a side: icon, name, and a quiet × on the right rail.
@MainActor
final class SettingsLayoutCell: NSView {
    let removeButton = NSButton()
    var onRemove: (() -> Void)?
    private let row: SettingsRow
    private var target: ClosureTarget?

    init(title: String, symbol: String) {
        removeButton.bezelStyle = .inline
        removeButton.isBordered = false
        removeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Remove")
        removeButton.contentTintColor = SettingsPalette.faint
        removeButton.setButtonType(.momentaryChange)
        SettingsControlSize.fix(removeButton, width: 20, height: 20)
        row = SettingsRow(title, symbol: symbol, control: removeButton)
        super.init(frame: .zero)
        let target = ClosureTarget { [weak self] in self?.onRemove?() }
        self.target = target
        removeButton.target = target
        removeButton.action = #selector(ClosureTarget.fire)
        addSubview(row)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        row.frame = bounds
    }
}

/// Row background: nothing but an inset hairline under every row but the last.
@MainActor
final class SettingsLayoutRowView: NSTableRowView {
    var isLast = false

    override func drawBackground(in dirtyRect: NSRect) {}
    override func drawSelection(in dirtyRect: NSRect) {}

    override func drawSeparator(in dirtyRect: NSRect) {}

    override func draw(_ dirtyRect: NSRect) {
        guard !isLast else { return }
        SettingsPalette.separator.setFill()
        let y = isFlipped ? bounds.maxY - 1 : bounds.minY
        NSRect(x: SettingsMetrics.rowPx, y: y, width: bounds.width - 2 * SettingsMetrics.rowPx, height: 1).fill()
    }
}
