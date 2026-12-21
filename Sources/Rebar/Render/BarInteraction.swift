import AppKit

/// Transparent hit-testing window layered over the bar minus the top 1 pt (SPEC §14.3).
/// It stays non-activating and never becomes key; the main bar panel ignores mouse
/// events so the top 1 pt passes through for the native auto-hidden menu bar to reveal.
@MainActor
final class BarInteractionPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Receives mouse/trackpad events for one bar and forwards bar-local points
/// (origin bottom-left, y up, matching `BarPanel.rootLayer`) to closures.
@MainActor
final class BarInteractionView: NSView {
    var onMouseDown: (@MainActor (CGPoint) -> Void)?
    var onMouseDragged: (@MainActor (CGPoint) -> Void)?
    var onMouseUp: (@MainActor (CGPoint) -> Void)?
    var onMouseMoved: (@MainActor (CGPoint?) -> Void)?
    var onRightMouseDown: (@MainActor (NSEvent) -> Void)?
    var onScrollWheel: (@MainActor (NSEvent) -> Void)?

    private var tracking: NSTrackingArea?

    override var acceptsFirstResponder: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    private func location(_ event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    override func mouseDown(with event: NSEvent) {
        onMouseDown?(location(event))
    }

    override func mouseDragged(with event: NSEvent) {
        onMouseDragged?(location(event))
    }

    override func mouseUp(with event: NSEvent) {
        onMouseUp?(location(event))
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightMouseDown?(event)
    }

    override func scrollWheel(with event: NSEvent) {
        onScrollWheel?(event)
    }

    override func mouseMoved(with event: NSEvent) {
        onMouseMoved?(location(event))
    }

    override func mouseEntered(with event: NSEvent) {
        onMouseMoved?(location(event))
    }

    override func mouseExited(with event: NSEvent) {
        onMouseMoved?(nil)
    }
}
