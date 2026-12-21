import AppKit
import QuartzCore

/// Borderless, non-activating popup window: never activates rebar or becomes main.
/// It may become the key window without activating the app so Escape reaches the
/// popup without an Accessibility grant; it releases with its host reference on close.
@MainActor
final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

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
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) - 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        hasShadow = true // the window server follows the rounded alpha; a layer shadow would be clipped
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = false
        animationBehavior = .none
        isReleasedWhenClosed = false // ARC releases the window when PopupHost drops it
        isMovable = false
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = false
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel?()
            return
        }
        super.keyDown(with: event)
    }

    var onCancel: (() -> Void)?

    /// One-shot 0.15 s fade + 4 pt drop of the whole window, so its shadow moves with it.
    func present(at target: CGRect, reduceMotion: Bool) {
        if reduceMotion {
            setFrame(target, display: true)
            orderFrontRegardless()
            return
        }
        alphaValue = 0
        setFrame(target.offsetBy(dx: 0, dy: PopupMetrics.dropDistance), display: true)
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = PopupMetrics.openDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
            animator().setFrame(target, display: true)
        }
    }
}

/// Popup body view: draws the layout with Core Animation and routes clicks to popup actions.
@MainActor
final class PopupContentView: NSView {
    var hitRegions: [PopupHitRegion] = []
    var onAction: ((PopupAction) -> Void)?

    private let textRenderer: TextRenderer
    private let contentLayer = SlotLayer()
    private let backdrop = NSVisualEffectView()
    private let canvas = NSView()

    init(frame: CGRect, textRenderer: TextRenderer) {
        self.textRenderer = textRenderer
        super.init(frame: frame)
        backdrop.material = .popover
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.maskImage = Self.roundedMask(radius: PopupMetrics.cornerRadius)
        canvas.wantsLayer = true
        for view in [backdrop, canvas] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        contentLayer.frame = bounds
        contentLayer.isOpaque = false
        canvas.layer?.addSublayer(contentLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isOpaque: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { self }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let hit = hitRegions.reversed().first(where: { $0.rect.contains(point) }) else { return }
        onAction?(hit.action)
    }

    /// Applies geometry, colors and shadow for a freshly built popup layout.
    func apply(
        layout: PopupLayout,
        tokens: ThemeTokens,
        appearance: ColorAppearance,
        scale: Double
    ) {
        hitRegions = layout.hitRegions
        let boundsRect = CGRect(origin: .zero, size: layout.size)
        let pixelScale = max(scale, 1)
        let fill = tokens.pillBg.resolve(appearance)
        // A translucent `pill_bg` (the system theme) sits on real blur, not on bare desktop.
        backdrop.isHidden = fill.a >= 1

        guard let surface = canvas.layer else { return }
        surface.contentsScale = CGFloat(pixelScale)
        surface.backgroundColor = fill.a >= 1 ? Self.cgColor(fill) : CGColor.clear
        surface.cornerRadius = PopupMetrics.cornerRadius
        surface.borderWidth = PopupMetrics.borderWidth / pixelScale
        surface.borderColor = Self.cgColor(tokens.pillBorder.resolve(appearance))

        contentLayer.frame = boundsRect
        contentLayer.contentsScale = CGFloat(pixelScale)
        let painter = PopupPainter(textRenderer: textRenderer, scale: scale, drawOps: layout.drawOps)
        contentLayer.render = { context in painter.draw(in: context) }
        contentLayer.setNeedsDisplay()
    }

    private static func roundedMask(radius: Double) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    private static func cgColor(_ color: RGBA) -> CGColor {
        CGColor(srgbRed: CGFloat(color.r), green: CGFloat(color.g), blue: CGFloat(color.b), alpha: CGFloat(color.a))
    }
}
