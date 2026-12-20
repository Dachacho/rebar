import AppKit
import QuartzCore

/// One display's bar window: borderless, non-activating, above normal windows and
/// just below the auto-hidden native menu bar. Never becomes key or main.
@MainActor
final class BarPanel: NSPanel {
    /// Root Core Animation layer; pill layers are sublayers of this layer.
    let rootLayer = SlotLayer()

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// The bar sits at the very top of the screen, overlapping the auto-hidden menu bar
    /// region; AppKit's default constraint would push it below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    init(frame: CGRect) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        configureWindow()
        configureContent(size: frame.size)
    }

    private func configureWindow() {
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) - 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        animationBehavior = .none
        isReleasedWhenClosed = false
        isMovable = false
        isMovableByWindowBackground = false
    }

    private func configureContent(size: CGSize) {
        let host = NSView(frame: CGRect(origin: .zero, size: size))
        host.wantsLayer = true
        host.autoresizingMask = [.width, .height]
        host.layer?.backgroundColor = NSColor.clear.cgColor
        host.layer?.isOpaque = false
        host.layer?.masksToBounds = false

        rootLayer.frame = CGRect(origin: .zero, size: size)
        rootLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        rootLayer.contentsScale = 1
        rootLayer.isOpaque = false
        rootLayer.masksToBounds = false
        rootLayer.needsDisplayOnBoundsChange = true
        host.layer?.addSublayer(rootLayer)

        contentView = host
    }
}
