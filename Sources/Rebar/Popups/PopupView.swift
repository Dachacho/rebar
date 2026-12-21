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
        hasShadow = false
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
}

/// Popup body view: draws the layout with Core Animation and routes clicks to popup actions.
@MainActor
final class PopupContentView: NSView {
    var hitRegions: [PopupHitRegion] = []
    var onAction: ((PopupAction) -> Void)?

    private let textRenderer: TextRenderer
    private let contentLayer = SlotLayer()

    init(frame: CGRect, textRenderer: TextRenderer) {
        self.textRenderer = textRenderer
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        contentLayer.frame = bounds
        contentLayer.masksToBounds = true
        contentLayer.cornerRadius = PopupMetrics.cornerRadius
        contentLayer.isOpaque = false
        layer?.addSublayer(contentLayer)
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
        let pillBg = tokens.pillBg.resolve(appearance)
        let pillBorder = tokens.pillBorder.resolve(appearance)

        layer?.backgroundColor = Self.cgColor(pillBg)
        layer?.cornerRadius = PopupMetrics.cornerRadius
        layer?.borderWidth = PopupMetrics.borderWidth / pixelScale
        layer?.borderColor = Self.cgColor(pillBorder)
        layer?.masksToBounds = false
        layer?.shadowColor = CGColor.black
        layer?.shadowOpacity = appearance == .dark
            ? PopupMetrics.shadowDarkOpacity
            : PopupMetrics.shadowLightOpacity
        layer?.shadowRadius = PopupMetrics.shadowRadius
        layer?.shadowOffset = CGSize(width: 0, height: -PopupMetrics.shadowOffsetY)
        layer?.shadowPath = CGPath(
            roundedRect: boundsRect,
            cornerWidth: PopupMetrics.cornerRadius,
            cornerHeight: PopupMetrics.cornerRadius,
            transform: nil
        )
        if let rootLayer = layer, rootLayer.contentsScale != CGFloat(pixelScale) {
            rootLayer.contentsScale = CGFloat(pixelScale)
        }

        contentLayer.frame = boundsRect
        contentLayer.contentsScale = CGFloat(pixelScale)
        contentLayer.cornerRadius = PopupMetrics.cornerRadius
        contentLayer.masksToBounds = true
        let painter = PopupPainter(textRenderer: textRenderer, scale: scale, drawOps: layout.drawOps)
        contentLayer.render = { context in painter.draw(in: context) }
        contentLayer.setNeedsDisplay()
    }

    /// One-shot 0.15 s fade + 4 pt drop; instant under Reduce Motion.
    func playOpenAnimation(reduceMotion: Bool) {
        guard let root = layer else { return }
        if reduceMotion {
            root.removeAnimation(forKey: "popupOpenFade")
            root.removeAnimation(forKey: "popupOpenDrop")
            return
        }
        let timing = CAMediaTimingFunction(name: .easeOut)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = PopupMetrics.openDuration
        fade.timingFunction = timing
        root.add(fade, forKey: "popupOpenFade")

        let drop = CABasicAnimation(keyPath: "transform.translation.y")
        drop.fromValue = PopupMetrics.dropDistance
        drop.toValue = 0
        drop.duration = PopupMetrics.openDuration
        drop.timingFunction = timing
        root.add(drop, forKey: "popupOpenDrop")
    }

    private static func cgColor(_ color: RGBA) -> CGColor {
        CGColor(srgbRed: CGFloat(color.r), green: CGFloat(color.g), blue: CGFloat(color.b), alpha: CGFloat(color.a))
    }
}
