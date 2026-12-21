import AppKit
import Foundation

/// Spaceman's settings pieces in AppKit (`spaceman:docs/design-system.md`): a page with one
/// text rail, titled cards of fixed-height rows, captions. Laid out by hand on the tokens in
/// `SettingsMetrics`, drawn in `draw(_:)` so the same code renders live and in
/// `rebar settings --snap`.

/// One settings page: title, then sections (label + card) and captions, in a scroll view.
/// Cards stop growing at `contentMax` and centre in a wider panel.
@MainActor
class SettingsPage: NSView, SettingsSectionControl {
    let binder: SettingsBinder
    private let scrollView = NSScrollView()
    private let document = FlippedView()
    private var blocks: [Block] = []

    private enum Block {
        case title(NSTextField)
        case label(NSTextField)
        case card(SettingsCard)
        case caption(NSTextField)
        case view(NSView, height: CGFloat)
    }

    init(model: SettingsConfigModel, title: String) {
        self.binder = SettingsBinder(model: model)
        super.init(frame: .zero)
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.documentView = document
        addSubview(scrollView)
        let titleLabel = SettingsType.label(title, font: SettingsType.title, color: SettingsPalette.text)
        document.addSubview(titleLabel)
        blocks.append(.title(titleLabel))
    }

    required init?(coder: NSCoder) { nil }

    /// A titled card. `label` nil gives a card with no heading.
    @discardableResult
    func addSection(_ label: String?, rows: [NSView]) -> SettingsCard {
        if let label {
            let field = SettingsType.label(label, font: SettingsType.sectionLabel, color: SettingsPalette.muted)
            document.addSubview(field)
            blocks.append(.label(field))
        }
        let card = SettingsCard(rows: rows)
        document.addSubview(card)
        blocks.append(.card(card))
        return card
    }

    /// A line of copy under the card above it.
    func addCaption(_ text: String) {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = SettingsType.description
        field.textColor = SettingsPalette.muted
        document.addSubview(field)
        blocks.append(.caption(field))
    }

    func addView(_ view: NSView, height: CGFloat) {
        document.addSubview(view)
        blocks.append(.view(view, height: height))
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        let column = min(SettingsMetrics.contentMax, bounds.width - 2 * SettingsMetrics.rowPx)
        let x = ((bounds.width - column) / 2).rounded()
        let rail = x + SettingsMetrics.rowPx
        let textWidth = column - 2 * SettingsMetrics.rowPx
        var y: CGFloat = 0
        var previous: Block?
        for block in blocks where !Self.view(of: block).isHidden {
            switch block {
            case .title(let field):
                field.frame = NSRect(x: rail, y: (SettingsMetrics.headerH - 20) / 2, width: textWidth, height: 20)
                y = SettingsMetrics.headerH
            case .label(let field):
                if previous.map(Self.isCardLike) == true { y += SettingsMetrics.sectionGap }
                field.frame = NSRect(x: rail, y: y, width: textWidth, height: 16)
                y += 16 + SettingsMetrics.labelGap
            case .card(let card):
                if case .card? = previous { y += SettingsMetrics.sectionGap }
                if case .caption? = previous { y += SettingsMetrics.sectionGap }
                let height = card.preferredHeight
                card.frame = NSRect(x: x, y: y, width: column, height: height)
                y += height
            case .caption(let field):
                y += SettingsMetrics.labelGap
                field.preferredMaxLayoutWidth = textWidth
                let height = ceil(field.sizeThatFits(NSSize(width: textWidth, height: 1000)).height)
                field.frame = NSRect(x: rail, y: y, width: textWidth, height: height)
                y += height
            case .view(let view, let height):
                if previous.map(Self.isCardLike) == true { y += SettingsMetrics.sectionGap }
                view.frame = NSRect(x: x, y: y, width: column, height: height)
                y += height
            }
            previous = block
        }
        y += SettingsMetrics.sectionGap + SettingsMetrics.rowPx
        document.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height, y))
    }

    private static func view(of block: Block) -> NSView {
        switch block {
        case .title(let field), .label(let field), .caption(let field): field
        case .card(let card): card
        case .view(let view, _): view
        }
    }

    private static func isCardLike(_ block: Block) -> Bool {
        switch block {
        case .card, .caption, .view: true
        case .title, .label: false
        }
    }

    /// Re-measures after rows were added or removed.
    func relayout() {
        for case .card(let card) in blocks {
            card.needsLayout = true
            card.needsDisplay = true
            card.rows.forEach { $0.needsLayout = true }
        }
        needsLayout = true
    }

    func refreshFromModel() {
        binder.refresh()
    }

    func setEditingEnabled(_ enabled: Bool) {
        SettingsControlState.setEnabled(enabled, in: self)
    }
}

/// A card: rounded `card` fill, hairline ring, rows separated by inset hairlines.
@MainActor
final class SettingsCard: NSView {
    private(set) var rows: [NSView]

    override var isFlipped: Bool { true }

    init(rows: [NSView]) {
        self.rows = rows
        super.init(frame: .zero)
        rows.forEach(addSubview)
    }

    required init?(coder: NSCoder) { nil }

    func setRows(_ newRows: [NSView]) {
        rows.forEach { $0.removeFromSuperview() }
        rows = newRows
        rows.forEach(addSubview)
        needsLayout = true
        needsDisplay = true
    }

    var preferredHeight: CGFloat {
        rows.filter { !$0.isHidden }.reduce(0) { $0 + Self.height(of: $1) }
    }

    private static func height(of row: NSView) -> CGFloat {
        (row as? SettingsRow)?.preferredHeight ?? row.frame.height
    }

    override func layout() {
        super.layout()
        var y: CGFloat = 0
        for row in rows where !row.isHidden {
            let height = Self.height(of: row)
            row.frame = NSRect(x: 0, y: y, width: bounds.width, height: height)
            y += height
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
            xRadius: SettingsMetrics.Radius.lg, yRadius: SettingsMetrics.Radius.lg
        )
        SettingsPalette.card.setFill()
        shape.fill()
        SettingsPalette.ring.setStroke()
        shape.lineWidth = 1
        shape.stroke()
        SettingsPalette.separator.setFill()
        let visible = rows.filter { !$0.isHidden }
        for row in visible.dropLast() {
            NSRect(
                x: SettingsMetrics.rowPx, y: row.frame.maxY - 0.5,
                width: bounds.width - 2 * SettingsMetrics.rowPx, height: 1
            ).fill()
        }
    }
}

/// A settings row: optional leading icon, title, optional description, control on the right rail.
/// A row never paints a hover; only its control reacts.
@MainActor
final class SettingsRow: NSView {
    private let titleField: NSTextField
    private let descriptionField: NSTextField?
    private let iconView: NSImageView?
    let control: NSView?

    override var isFlipped: Bool { true }

    init(_ title: String, description: String? = nil, symbol: String? = nil, control: NSView?) {
        titleField = SettingsType.label(title, font: SettingsType.row, color: SettingsPalette.text)
        descriptionField = description.map {
            SettingsType.label($0, font: SettingsType.description, color: SettingsPalette.muted)
        }
        iconView = symbol.flatMap(SettingsSymbols.imageView)
        self.control = control
        super.init(frame: .zero)
        [titleField, descriptionField, iconView, control].compactMap { $0 }.forEach(addSubview)
    }

    required init?(coder: NSCoder) { nil }

    var preferredHeight: CGFloat {
        descriptionField == nil ? SettingsMetrics.rowH : SettingsMetrics.rowHDescribed
    }

    func setTitle(_ title: String) { titleField.stringValue = title }
    func setDescription(_ text: String) { descriptionField?.stringValue = text }

    override func layout() {
        super.layout()
        let px = SettingsMetrics.rowPx
        var textX = px
        if let iconView {
            let size = SettingsMetrics.icon
            iconView.frame = NSRect(x: px, y: ((bounds.height - size) / 2).rounded(), width: size, height: size)
            textX = px + SettingsMetrics.iconLead
        }
        var controlMinX = bounds.width - px
        if let control {
            let size = SettingsControlSize.of(control)
            controlMinX = bounds.width - px - size.width
            control.frame = NSRect(
                x: controlMinX, y: ((bounds.height - size.height) / 2).rounded(),
                width: size.width, height: size.height
            )
        }
        let textWidth = max(0, controlMinX - SettingsMetrics.controlGap * 2 - textX)
        if let descriptionField {
            let top = ((bounds.height - 36) / 2).rounded()
            titleField.frame = NSRect(x: textX, y: top, width: textWidth, height: 18)
            descriptionField.frame = NSRect(x: textX, y: top + 20, width: textWidth, height: 16)
        } else {
            titleField.frame = NSRect(x: textX, y: ((bounds.height - 18) / 2).rounded(), width: textWidth, height: 18)
        }
    }
}

/// Several controls on one row, right-aligned with `controlGap` between them.
@MainActor
final class SettingsControlGroup: NSView {
    private let items: [NSView]

    override var isFlipped: Bool { true }

    init(_ items: [NSView]) {
        self.items = items
        super.init(frame: .zero)
        items.forEach(addSubview)
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        let sizes = items.filter { !$0.isHidden }.map(SettingsControlSize.of)
        let width = sizes.reduce(0) { $0 + $1.width } + CGFloat(max(0, sizes.count - 1)) * SettingsMetrics.controlGap
        return NSSize(width: width, height: sizes.map(\.height).max() ?? 0)
    }

    override func layout() {
        super.layout()
        var x: CGFloat = 0
        for item in items where !item.isHidden {
            let size = SettingsControlSize.of(item)
            item.frame = NSRect(x: x, y: ((bounds.height - size.height) / 2).rounded(), width: size.width, height: size.height)
            x += size.width + SettingsMetrics.controlGap
        }
    }
}

@MainActor
enum SettingsControlSize {
    /// A control's size: an explicit frame wins (fixed-width fields), else its fitting size.
    static func of(_ view: NSView) -> NSSize {
        if let fixed = view.identifier?.rawValue, fixed == fixedSizeID { return view.frame.size }
        // A control's cell knows its full width (title, bezel, padding); intrinsic size can
        // come back short for push buttons and truncating labels.
        if let cell = (view as? NSControl)?.cell, !(view is NSSwitch) {
            let size = cell.cellSize
            if size.width > 0, size.height > 0, size.width < 10_000 {
                return NSSize(width: ceil(size.width), height: ceil(size.height))
            }
        }
        let intrinsic = view.intrinsicContentSize
        if intrinsic.width > 0, intrinsic.height > 0 { return intrinsic }
        return view.fittingSize
    }

    static let fixedSizeID = "rebar.fixed-size"

    static func fix(_ view: NSView, width: CGFloat, height: CGFloat) {
        view.identifier = NSUserInterfaceItemIdentifier(fixedSizeID)
        view.frame.size = NSSize(width: width, height: height)
    }
}

@MainActor
enum SettingsSymbols {
    static func imageView(_ name: String) -> NSImageView? {
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let view = NSImageView(image: image.withSymbolConfiguration(config) ?? image)
        view.contentTintColor = SettingsPalette.muted
        view.imageScaling = .scaleProportionallyDown
        return view
    }
}
