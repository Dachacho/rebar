import AppKit
import QuartzCore

/// One display's bar window: borderless, non-activating, above normal windows and
/// just below the auto-hidden native menu bar. Never becomes key or main.
/// The main window draws the bar and ignores mouse events; a transparent interaction
/// window covers the bar minus the top 1 pt (SPEC §14.3) and receives mouse events.
@MainActor
final class BarPanel: NSPanel {
    /// Top edge strip left to the native auto-hide menu bar reveal.
    static let topPassThroughHeight: Double = 1

    /// Root Core Animation layer; pill layers are sublayers of this layer.
    let rootLayer = SlotLayer()
    /// Transparent mouse region (bar height minus the top 1 pt pass-through strip).
    let interactionView = BarInteractionView()
    private let interactionPanel: BarInteractionPanel
    /// System blur behind the bar (`bar.blur`), like the macOS menu bar's material.
    private let backdrop = NSVisualEffectView()
    /// Layer-backed container holding backdrop + root so both fade together under the menu bar.
    private let container = NSView()

    private var interactionEnabled = true
    private var menuRevealed = false
    private var contentVisible = true

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// The bar sits at the very top of the screen, overlapping the auto-hidden menu bar
    /// region; AppKit's default constraint would push it below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    init(frame: CGRect) {
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) - 1)
        let overlayFrame = Self.overlayFrame(for: frame)
        self.interactionPanel = BarInteractionPanel(
            contentRect: overlayFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        configureWindow(level: level)
        configureInteractionPanel(level: level)
        configureContent(size: frame.size)
    }

    private func configureWindow(level: NSWindow.Level) {
        self.level = level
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

    private func configureInteractionPanel(level: NSWindow.Level) {
        interactionPanel.level = level
        interactionPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        interactionPanel.hidesOnDeactivate = false
        interactionPanel.hasShadow = false
        interactionPanel.isOpaque = false
        interactionPanel.backgroundColor = .clear
        interactionPanel.ignoresMouseEvents = false
        interactionPanel.animationBehavior = .none
        interactionPanel.isReleasedWhenClosed = false
        interactionPanel.isMovable = false
        interactionPanel.isMovableByWindowBackground = false
        interactionPanel.acceptsMouseMovedEvents = true
        interactionPanel.contentView = interactionView
        interactionView.frame = CGRect(origin: .zero, size: interactionPanel.frame.size)
        interactionView.autoresizingMask = [.width, .height]
    }

    private func configureContent(size: CGSize) {
        container.frame = CGRect(origin: .zero, size: size)
        container.autoresizingMask = [.width, .height]
        container.wantsLayer = true
        if container.layer == nil { container.layer = CALayer() }
        container.layer?.backgroundColor = NSColor.clear.cgColor
        container.layer?.isOpaque = false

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
        contentView = container
    }

    private static func overlayFrame(for frame: CGRect) -> CGRect {
        let height = max(0, frame.height - topPassThroughHeight)
        return CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: height)
    }

    /// Moves both the drawing window and its interaction region.
    func applyFrame(_ frame: CGRect) {
        if self.frame != frame { setFrame(frame, display: true) }
        let overlay = Self.overlayFrame(for: frame)
        if interactionPanel.frame != overlay { interactionPanel.setFrame(overlay, display: true) }
        if interactionView.frame.size != overlay.size {
            interactionView.frame = CGRect(origin: .zero, size: overlay.size)
        }
        syncInteractionOrder()
    }

    /// Shows or hides the system blur and pins the panel's appearance so the
    /// material matches the bar's resolved light/dark mode.
    func applyBackdrop(blur: Bool, dark: Bool) {
        let name: NSAppearance.Name = dark ? .darkAqua : .aqua
        if appearance?.name != name { appearance = NSAppearance(named: name) }
        if backdrop.isHidden == blur { backdrop.isHidden = !blur }
    }

    // MARK: - Ordering / visibility

    var barAlpha: CGFloat {
        get { alphaValue }
        set {
            if alphaValue != newValue { alphaValue = newValue }
            if interactionPanel.alphaValue != newValue { interactionPanel.alphaValue = newValue }
            syncInteractionOrder()
        }
    }

    func orderBarFrontRegardless() {
        orderFrontRegardless()
        syncInteractionOrder()
    }

    func orderBarOut() {
        orderOut(nil)
        interactionPanel.orderOut(nil)
    }

    private func syncInteractionOrder() {
        let shouldShow = interactionEnabled && isVisible && alphaValue > 0 && interactionPanel.frame.height > 0
        if shouldShow {
            if !interactionPanel.isVisible { interactionPanel.orderFrontRegardless() }
        } else if interactionPanel.isVisible {
            interactionPanel.orderOut(nil)
        }
    }

    /// Fades the bar's drawn content (backdrop + layers) under the native menu bar
    /// (SPEC §14.3). Instant when Reduce Motion is on.
    func setMenuRevealed(_ revealed: Bool) {
        guard menuRevealed != revealed else { return }
        menuRevealed = revealed
        interactionEnabled = !revealed
        if revealed { interactionView.onMouseMoved?(nil) }
        setContentVisible(!revealed)
        syncInteractionOrder()
    }

    private func setContentVisible(_ visible: Bool) {
        guard contentVisible != visible else { return }
        contentVisible = visible
        guard let layer = container.layer else { return }
        let target: Float = visible ? 1 : 0
        if Motion.reduceMotion {
            layer.removeAnimation(forKey: "menuReveal")
            layer.opacity = target
            return
        }
        let from = layer.presentation()?.opacity ?? layer.opacity
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = from
        animation.toValue = target
        animation.duration = Motion.menuFadeDuration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.opacity = target
        layer.add(animation, forKey: "menuReveal")
    }
}
