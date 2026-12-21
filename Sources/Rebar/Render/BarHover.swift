import AppKit
import QuartzCore

/// A hover target in bar-local coordinates (origin bottom-left, y up).
struct HoverRegion: Equatable {
    var rect: CGRect
    var anchorX: Double
    var message: String
}

/// Tracks tooltip elements rendered by the bar and shows a minimal popup while hovered.
/// Milestone 9 replaces `BarTooltip` with the full popup host; hover regions stay here.
@MainActor
final class BarHoverController {
    private struct DisplaySpec {
        var panel: BarPanel
        var screen: NSScreen
        var tokens: ThemeTokens
        var appearance: ColorAppearance
        var font: ResolvedFont
    }

    private var specs: [String: DisplaySpec] = [:]
    private var regions: [String: [HoverRegion]] = [:]
    private var hoveredDisplay: String?
    private var hoverPoint: CGPoint?
    private let tooltip = BarTooltip()


    func update(
        uuid: String,
        panel: BarPanel,
        screen: NSScreen,
        laidOut: [LaidOutPill],
        tokens: ThemeTokens,
        appearance: ColorAppearance,
        font: ResolvedFont
    ) {
        specs[uuid] = DisplaySpec(
            panel: panel,
            screen: screen,
            tokens: tokens,
            appearance: appearance,
            font: font
        )
        let collected = Self.regions(for: laidOut)
        regions[uuid] = collected
        guard hoveredDisplay == uuid, let point = hoverPoint else { return }
        if collected.contains(where: { $0.rect.contains(point) }) {
            present(uuid: uuid, point: point)
        } else {
            dismiss(uuid: uuid)
        }
    }

    func handle(uuid: String, point: CGPoint) {
        hoveredDisplay = uuid
        hoverPoint = point
        present(uuid: uuid, point: point)
    }

    func exit(uuid: String) {
        hoverPoint = nil
        dismiss(uuid: uuid)
    }

    func dismiss(uuid: String) {
        if hoveredDisplay == uuid {
            hoveredDisplay = nil
            tooltip.hide()
        }
    }

    func remove(uuid: String) {
        dismiss(uuid: uuid)
        specs.removeValue(forKey: uuid)
        regions.removeValue(forKey: uuid)
    }

    private func present(uuid: String, point: CGPoint) {
        guard let spec = specs[uuid],
              let region = regions[uuid]?.first(where: { $0.rect.contains(point) }) else {
            tooltip.hide()
            return
        }
        tooltip.show(
            region.message,
            anchorX: Double(spec.panel.frame.minX) + region.anchorX,
            topY: Double(spec.panel.frame.minY) - 6,
            screen: spec.screen,
            tokens: spec.tokens,
            appearance: spec.appearance,
            font: spec.font
        )
    }

    static func regions(for laidOut: [LaidOutPill]) -> [HoverRegion] {
        var collected: [HoverRegion] = []
        for pill in laidOut {
            collect(pill.elements, pillFrame: pill.frame, into: &collected)
        }
        return collected
    }

    private static func collect(
        _ elements: [LaidOutElement],
        pillFrame: CGRect,
        into regions: inout [HoverRegion]
    ) {
        let pad = 4.0
        for item in elements {
            if let message = item.element.tooltip, !message.isEmpty {
                let rect = CGRect(
                    x: pillFrame.minX + item.contentX - pad,
                    y: pillFrame.minY,
                    width: max(item.contentWidth, 1) + pad * 2,
                    height: pillFrame.height
                )
                regions.append(
                    HoverRegion(
                        rect: rect,
                        anchorX: Double(pillFrame.minX + item.contentX) + Double(item.contentWidth) / 2,
                        message: message
                    )
                )
            }
            if case .chip = item.element.content {
                collect(item.children, pillFrame: pillFrame, into: &regions)
            }
        }
    }
}

/// Minimal tooltip panel (SPEC §14.2 hover popup). Replaced by the §14.5 host in milestone 9.
@MainActor
final class BarTooltip {
    private let padding = 12.0
    private let maxTextWidth = 260.0
    private var panel: NSPanel?
    private var content: NSView?
    private var label: NSTextField?
    private var signature: String?

    func show(
        _ message: String,
        anchorX: Double,
        topY: Double,
        screen: NSScreen,
        tokens: ThemeTokens,
        appearance: ColorAppearance,
        font: ResolvedFont
    ) {
        let nsFont = Self.nsFont(font.size, weight: font.weight, name: font.name)
        let ink = tokens.text.resolve(appearance)
        // A translucent `pill_bg` has nothing behind it here; use a solid ground instead.
        let pillBg = tokens.pillBg.resolve(appearance)
        let solid = appearance == .dark ? 0.16 : 0.97
        let background = pillBg.a >= 1 ? pillBg : RGBA(r: solid, g: solid, b: solid)
        let border = tokens.pillBorder.resolve(appearance)
        let signature = "\(message)|\(anchorX)|\(topY)|\(appearance.rawValue)|\(Self.key(background))|\(Self.key(ink))"
        if self.signature == signature, panel?.isVisible == true { return }
        self.signature = signature

        let attributes: [NSAttributedString.Key: Any] = [
            .font: nsFont,
            .foregroundColor: Self.nsColor(ink),
        ]
        let attributed = NSAttributedString(string: message, attributes: attributes)
        let textBounds = attributed.boundingRect(
            with: CGSize(width: maxTextWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let textWidth = min(maxTextWidth, max(1, ceil(Double(textBounds.width))))
        let textHeight = max(ceil(Double(textBounds.height)), Double(nsFont.ascender - nsFont.descender))
        let width = textWidth + padding * 2
        let height = textHeight + padding * 2
        let screenFrame = screen.frame
        let x = min(
            max(Double(screenFrame.minX) + 8, anchorX - width / 2),
            Double(screenFrame.maxX) - 8 - width
        )
        let y = max(Double(screenFrame.minY) + 8, topY - height)

        let (targetPanel, targetContent, targetLabel) = ensureViews()
        targetPanel.setFrame(CGRect(x: x, y: y, width: width, height: height), display: true)
        targetContent.frame = CGRect(x: 0, y: 0, width: width, height: height)
        targetContent.layer?.backgroundColor = Self.cgColor(background)
        targetContent.layer?.borderColor = Self.cgColor(border)
        targetLabel.attributedStringValue = attributed
        targetLabel.frame = CGRect(
            x: padding, y: padding, width: textWidth, height: textHeight
        )
        targetPanel.orderFrontRegardless()
    }

    func hide() {
        signature = nil
        panel?.orderOut(nil)
    }

    private func ensureViews() -> (NSPanel, NSView, NSTextField) {
        if let panel, let content, let label { return (panel, content, label) }
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.isMovable = false

        let view = NSView(frame: .zero)
        view.wantsLayer = true
        view.layer?.cornerRadius = 10
        view.layer?.borderWidth = 1
        view.layer?.masksToBounds = true

        let label = NSTextField(frame: .zero)
        label.isEditable = false
        label.isSelectable = false
        label.isBordered = false
        label.drawsBackground = false
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 0
        label.usesSingleLineMode = false
        label.cell?.wraps = true
        label.cell?.isScrollable = false
        view.addSubview(label)
        panel.contentView = view

        self.panel = panel
        self.content = view
        self.label = label
        return (panel, view, label)
    }

    private static func nsFont(_ size: Double, weight: FontWeight, name: String) -> NSFont {
        let nsWeight: NSFont.Weight
        switch weight {
        case .regular: nsWeight = .regular
        case .medium: nsWeight = .medium
        case .semibold: nsWeight = .semibold
        case .bold: nsWeight = .bold
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || ["system", "sf pro"].contains(trimmed.lowercased()) {
            return NSFont.systemFont(ofSize: CGFloat(size), weight: nsWeight)
        }
        if trimmed.caseInsensitiveCompare("SF Mono") == .orderedSame {
            return NSFont.monospacedSystemFont(ofSize: CGFloat(size), weight: nsWeight)
        }
        return NSFont(name: trimmed, size: CGFloat(size)) ?? NSFont.systemFont(ofSize: CGFloat(size), weight: nsWeight)
    }

    private static func nsColor(_ color: RGBA) -> NSColor {
        NSColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: color.a)
    }

    private static func cgColor(_ color: RGBA) -> CGColor {
        CGColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: color.a)
    }

    private static func key(_ color: RGBA) -> String {
        "\(color.r),\(color.g),\(color.b),\(color.a)"
    }
}

/// Transparent overlay that reports pointer movement over the bar in window-local coordinates.
@MainActor
final class HoverTrackingView: NSView {
    var onMove: ((CGPoint) -> Void)?
    var onExit: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?

    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
        )
    }

    override func mouseMoved(with event: NSEvent) {
        onMove?(convert(event.locationInWindow, from: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        onMove?(convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        onExit?()
    }
}
