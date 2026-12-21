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

@MainActor
protocol SettingsSectionControl: AnyObject {
    func refreshFromModel()
    func setEditingEnabled(_ enabled: Bool)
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
