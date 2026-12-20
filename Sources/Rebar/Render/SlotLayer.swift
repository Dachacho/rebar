import AppKit
import QuartzCore

/// Carries the non-Sendable drawing context through the `MainActor.assumeIsolated`
/// boundary in `SlotLayer.draw(in:)`; Core Animation calls that on the main thread.
private struct SlotDrawContext: @unchecked Sendable {
    let context: CGContext
}

/// `CALayer` that paints its content with a stored, main-actor render closure.
/// The closure draws in non-flipped, bottom-left, y-up coordinates (the default for
/// standalone layers on macOS), matching `CGContext` directly.
@MainActor
final class SlotLayer: CALayer, @unchecked Sendable {
    /// Draws the layer's content. `nil` means the layer paints nothing itself
    /// (background color / border only).
    var render: (@MainActor (CGContext) -> Void)?

    override init() {
        super.init()
        isOpaque = false
        masksToBounds = false
        isGeometryFlipped = false
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    nonisolated override func draw(in ctx: CGContext) {
        // Core Animation commits window-backed layer trees on the main thread, so the
        // draw pass is already there; `assumeIsolated` gives the closure its actor.
        let box = SlotDrawContext(context: ctx)
        MainActor.assumeIsolated {
            render?(box.context)
        }
    }
}
