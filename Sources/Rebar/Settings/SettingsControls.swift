import AppKit
import Foundation

/// Target/action helper for controls whose action is a closure.
@MainActor
final class ClosureTarget: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
        super.init()
    }

    @objc func fire() {
        handler()
    }
}

/// Target/action helper for `NSColorWell` (passes the new color).
@MainActor
final class ColorClosureTarget: NSObject {
    private let handler: (NSColor) -> Void

    init(_ handler: @escaping (NSColor) -> Void) {
        self.handler = handler
        super.init()
    }

    @objc func fire(_ sender: NSColorWell) {
        handler(sender.color)
    }
}

/// Live text-change callback for `NSTextField` (writes while typing, debounced by the model).
@MainActor
final class TextChangeTarget: NSObject, NSTextFieldDelegate {
    private let handler: (String) -> Void

    init(_ handler: @escaping (String) -> Void) {
        self.handler = handler
        super.init()
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        handler(field.stringValue)
    }
}

enum SettingsColor {
    static func rgba(from color: NSColor) -> RGBA {
        let converted = color.usingColorSpace(.sRGB) ?? color
        return RGBA(
            r: Double(converted.redComponent),
            g: Double(converted.greenComponent),
            b: Double(converted.blueComponent),
            a: Double(converted.alphaComponent)
        )
    }

    static func nsColor(from rgba: RGBA) -> NSColor {
        NSColor(srgbRed: CGFloat(rgba.r), green: CGFloat(rgba.g), blue: CGFloat(rgba.b), alpha: CGFloat(rgba.a))
    }
}

@MainActor
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Base for a scrolled settings section: a vertical stack laid out manually
/// inside a flipped document view (no Auto Layout needed for the scroll host).
@MainActor
protocol SettingsSectionControl: AnyObject {
    func refreshFromModel()
    func setEditingEnabled(_ enabled: Bool)
}

@MainActor
class SettingsSectionView: NSView, SettingsSectionControl {
    let scrollView = NSScrollView()
    let stack = NSStackView()
    let documentView = FlippedView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        documentView.autoresizingMask = [.width]
        scrollView.documentView = documentView
        addSubview(scrollView)

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        documentView.addSubview(stack)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        let contentWidth = max(480, bounds.width - 48)
        stack.frame = NSRect(x: 0, y: 0, width: contentWidth, height: 0)
        stack.layoutSubtreeIfNeeded()
        let fitting = stack.fittingSize
        let height = max(0, fitting.height)
        stack.frame = NSRect(x: 24, y: 20, width: contentWidth, height: height)
        documentView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height, height + 40))
    }

    func clearStack() {
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
    }

    func addTitle(_ title: String) {
        let label = NSTextField(labelWithString: title)
        label.font = .boldSystemFont(ofSize: 13)
        label.textColor = .labelColor
        stack.addArrangedSubview(label)
        stack.setCustomSpacing(10, after: label)
    }

    func addCaption(_ text: String) {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = 460
        stack.addArrangedSubview(label)
    }

    func addRow(title: String, control: NSView) {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13)
        label.textColor = .labelColor
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 180).isActive = true
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        stack.addArrangedSubview(row)
    }

    func addFullWidth(_ view: NSView) {
        stack.addArrangedSubview(view)
    }

    /// Called after model changes (hand edit or another control) to sync values.
    func refreshFromModel() {}

    /// Disables interactive controls while the file is invalid (and re-enables on recovery).
    func setEditingEnabled(_ enabled: Bool) {
        SettingsControlState.setEnabled(enabled, in: self)
    }

    func finishLayout() {
        needsLayout = true
        if bounds.width > 0, bounds.height > 0 {
            layoutSubtreeIfNeeded()
        }
    }
}

@MainActor
enum SettingsControlState {
    static func setEnabled(_ enabled: Bool, in view: NSView) {
        for subview in view.subviews {
            if let field = subview as? NSTextField {
                if field.isEditable { field.isEnabled = enabled }
            } else if let control = subview as? NSControl {
                control.isEnabled = enabled
            } else if let scroll = subview as? NSScrollView, let document = scroll.documentView {
                setEnabled(enabled, in: document)
            } else {
                setEnabled(enabled, in: subview)
            }
        }
    }
}
