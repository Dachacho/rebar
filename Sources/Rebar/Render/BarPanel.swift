import AppKit
import QuartzCore

/// One display's bar window: borderless, non-activating, above normal windows and
/// just below the auto-hidden native menu bar. Never becomes key or main.
@MainActor
final class BarPanel: NSPanel {
    /// Root Core Animation layer; pill layers are sublayers of this layer.
    let rootLayer = SlotLayer()
    /// Hover callbacks (bar-local window coordinates) for tooltips; set by the renderer.
    var onHover: ((CGPoint) -> Void)?
    var onHoverExit: (() -> Void)?
    /// Right-click anywhere on the bar opens the context menu (SPEC §14.1).
    var onRightClick: ((NSEvent) -> Void)?

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }
    /// System blur behind the bar (`bar.blur`), like the macOS menu bar's material.
    private let backdrop = NSVisualEffectView()
    private let hoverView = HoverTrackingView(frame: .zero)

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
        // SPEC decision 40: panels accept mouse events but never activate or take focus.
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        isReleasedWhenClosed = false
        isMovable = false
        isMovableByWindowBackground = false
    }

    /// Shows or hides the system blur and pins the panel's appearance so the
    /// material matches the bar's resolved light/dark mode.
    func applyBackdrop(blur: Bool, dark: Bool) {
        let name: NSAppearance.Name = dark ? .darkAqua : .aqua
        if appearance?.name != name { appearance = NSAppearance(named: name) }
        if backdrop.isHidden == blur { backdrop.isHidden = !blur }
    }

    private func configureContent(size: CGSize) {
        let container = NSView(frame: CGRect(origin: .zero, size: size))
        container.autoresizingMask = [.width, .height]
        backdrop.frame = container.bounds
        backdrop.autoresizingMask = [.width, .height]
        backdrop.material = .menu
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.isHidden = true
        container.addSubview(backdrop)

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

        container.addSubview(host)

        hoverView.frame = container.bounds
        hoverView.autoresizingMask = [.width, .height]
        hoverView.onMove = { [weak self] point in self?.onHover?(point) }
        hoverView.onExit = { [weak self] in self?.onHoverExit?() }
        hoverView.onRightClick = { [weak self] event in self?.onRightClick?(event) }
        container.addSubview(hoverView)
        contentView = container
    }
}
