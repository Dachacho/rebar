import AppKit
import Foundation

/// The window's ground: `ground` fill behind the sidebar and the raised panel.
@MainActor
final class SettingsGroundView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        SettingsPalette.ground.setFill()
        bounds.fill()
    }
}

/// The raised content panel: `panel` fill at radius lg, a hairline ring, a top highlight in dark.
@MainActor
final class SettingsPanelView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let radius = SettingsMetrics.Radius.lg
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        SettingsPalette.panel.setFill()
        shape.fill()
        SettingsPalette.ring.setStroke()
        shape.lineWidth = 1
        shape.stroke()
        SettingsPalette.highlight.setFill()
        NSRect(x: radius, y: 1, width: bounds.width - 2 * radius, height: 1).fill()
    }
}

/// Sidebar: one compact row per page (icon + name), neutral selected fill, version in the foot.
@MainActor
final class SettingsSidebarView: NSView {
    struct Item {
        let title: String
        let symbol: String
    }

    var onSelect: ((Int) -> Void)?
    private(set) var selected = 0
    private let items: [Item]
    private var icons: [NSImageView] = []
    private var titles: [NSTextField] = []
    private let foot: NSTextField

    override var isFlipped: Bool { true }

    init(items: [Item], foot: String) {
        self.items = items
        self.foot = SettingsType.label(foot, font: SettingsType.meta, color: SettingsPalette.faint)
        super.init(frame: .zero)
        for item in items {
            let title = SettingsType.label(item.title, font: SettingsType.row, color: SettingsPalette.muted)
            addSubview(title)
            titles.append(title)
            if let icon = SettingsSymbols.imageView(item.symbol) {
                addSubview(icon)
                icons.append(icon)
            }
        }
        addSubview(self.foot)
        restyle()
    }

    required init?(coder: NSCoder) { nil }

    func select(_ index: Int) {
        guard items.indices.contains(index) else { return }
        selected = index
        restyle()
        needsDisplay = true
    }

    private func itemRect(_ index: Int) -> NSRect {
        let inset = SettingsMetrics.panelInset
        let pitch = SettingsMetrics.rowHCompact + 2
        return NSRect(
            x: inset, y: SettingsMetrics.headerH + CGFloat(index) * pitch,
            width: bounds.width - 2 * inset, height: SettingsMetrics.rowHCompact
        )
    }

    private func restyle() {
        for (index, title) in titles.enumerated() {
            title.textColor = index == selected ? SettingsPalette.text : SettingsPalette.muted
        }
        for (index, icon) in icons.enumerated() {
            icon.contentTintColor = index == selected ? SettingsPalette.text : SettingsPalette.muted
        }
    }

    override func layout() {
        super.layout()
        let size = SettingsMetrics.icon
        for index in items.indices {
            let rect = itemRect(index)
            let textX = rect.minX + SettingsMetrics.panelInset + SettingsMetrics.iconLead - 4
            if icons.indices.contains(index) {
                icons[index].frame = NSRect(
                    x: rect.minX + SettingsMetrics.panelInset, y: rect.minY + (rect.height - size) / 2,
                    width: size, height: size
                )
            }
            titles[index].frame = NSRect(x: textX, y: rect.minY + 5, width: rect.maxX - textX - 8, height: 18)
        }
        let px = SettingsMetrics.rowPx
        foot.frame = NSRect(x: px, y: bounds.height - px - 14, width: bounds.width - 2 * px, height: 14)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = itemRect(selected)
        SettingsPalette.selected.setFill()
        NSBezierPath(roundedRect: rect, xRadius: SettingsMetrics.Radius.sm, yRadius: SettingsMetrics.Radius.sm).fill()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let index = items.indices.first(where: { itemRect($0).contains(point) }) else { return }
        select(index)
        onSelect?(index)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Shown at the top of the panel while `config.toml` is invalid: what is wrong, and a way out.
@MainActor
final class SettingsBannerView: NSView {
    let label = SettingsType.label("", font: SettingsType.description, color: SettingsPalette.text)
    let button = NSButton(title: "Open in editor", target: nil, action: nil)
    private var target: ClosureTarget?

    override var isFlipped: Bool { true }

    init(onOpen: @escaping () -> Void) {
        super.init(frame: .zero)
        label.lineBreakMode = .byTruncatingMiddle
        button.bezelStyle = .rounded
        let target = ClosureTarget(onOpen)
        self.target = target
        button.target = target
        button.action = #selector(ClosureTarget.fire)
        addSubview(label)
        addSubview(button)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let px = SettingsMetrics.rowPx
        let size = button.fittingSize
        button.frame = NSRect(x: bounds.width - px - size.width, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        label.frame = NSRect(x: px, y: (bounds.height - 16) / 2, width: button.frame.minX - 2 * px, height: 16)
    }

    override func draw(_ dirtyRect: NSRect) {
        SettingsPalette.dangerWash.setFill()
        bounds.fill()
    }
}
