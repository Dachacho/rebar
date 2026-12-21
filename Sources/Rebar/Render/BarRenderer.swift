import AppKit
import os
import QuartzCore

private func makeBarCGColor(_ c: RGBA) -> CGColor {
    CGColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: CGFloat(c.a))
}

/// Owns one borderless panel per display and diffs pill layers against `BarSections`.
@MainActor
final class BarRenderer {
    struct RootDrawState: Equatable {
        var color: RGBA
        var hairline: RGBA
        var hairlineWidth: Double
        var width: Double
        var height: Double
    }

    final class PanelEntry {
        let uuid: String
        var screen: NSScreen
        var info: DisplayInfo
        let panel: BarPanel
        var layers: [String: SlotLayer] = [:]
        var models: [String: PillModel] = [:]
        var sections = BarSections()
        var errorBadge: String?
        var rootDraw: RootDrawState?
        var isOrderedFront = false
        var needsRender = true
        var contentScale: Double = 1
        var cgBounds: CGRect = .zero
        // Interaction state (SPEC §14.1, §14.3).
        var hitRegions: [BarHitRegion] = []
        var scrollRegions: [CGRect] = []
        var hoveredRegion: BarHitRegion?
        var pressedRegion: BarHitRegion?
        var hoveredModules: Set<String> = []
        var capsuleLayer: CALayer?
        var hoverLayer: CALayer?
        var capsuleFrame: CGRect?
        var capsuleChipID: String?
        var capsuleChipIDs: [String]?
        var capsuleVisible = false
        var interactionWired = false

        init(uuid: String, screen: NSScreen, info: DisplayInfo, panel: BarPanel, cgBounds: CGRect) {
            self.uuid = uuid
            self.screen = screen
            self.info = info
            self.panel = panel
            self.cgBounds = cgBounds
        }
    }

    var entries: [String: PanelEntry] = [:]
    var resolved: ResolvedConfig?
    var appearance: ColorAppearance = .dark
    private var isHidden = false
    var hiddenDisplays: Set<String> = []
    var menuRevealedDisplays: Set<String> = []
    private let textRenderer = TextRenderer()
    private let iconCache = IconCache()
    var hover = BarHoverController()

    /// Interaction hooks wired by `BarController`.
    var onClick: (@MainActor (DisplayInfo, BarHitRegion) -> Void)?
    var onScroll: (@MainActor (DisplayInfo, Double, Bool, Double) -> Void)?
    var onContextMenu: (@MainActor (DisplayInfo, NSEvent) -> Void)?
    var onHoverChange: (@MainActor (DisplayInfo, Set<String>) -> Void)?

    init() {}

    // MARK: - Displays

    /// Re-enumerates `NSScreen.screens`, creates/removes/repositions panels, returns display info.
    @discardableResult
    func syncDisplays() -> [DisplayInfo] {
        let screens = NSScreen.screens
        let mainScreen = NSScreen.main ?? screens.first
        let mainDisplayID = mainScreen.flatMap { Self.displayID(for: $0) }
        var seen: Set<String> = []
        var infos: [DisplayInfo] = []

        for (index, screen) in screens.enumerated() {
            let uuid: String
            if let resolvedUUID = Self.displayUUID(for: screen) {
                uuid = resolvedUUID
            } else {
                uuid = "UNKNOWN-\(index)"
                Log.render.error("display UUID unavailable; using fallback id \(uuid, privacy: .public)")
            }
            let isMain: Bool
            if let mainDisplayID, let displayID = Self.displayID(for: screen) {
                isMain = displayID == mainDisplayID
            } else {
                isMain = screen == mainScreen
            }
            let info = DisplayInfo(uuid: uuid, name: screen.localizedName, isMain: isMain)
            seen.insert(uuid)
            infos.append(info)

            let cgBounds = Self.displayID(for: screen).map(CGDisplayBounds) ?? .zero
            let entry: PanelEntry
            if let existing = entries[uuid] {
                existing.screen = screen
                existing.info = info
                existing.cgBounds = cgBounds
                entry = existing
            } else {
                let frame = Self.panelFrame(for: screen, barHeight: currentBarHeight)
                let panel = BarPanel(frame: frame)
                let created = PanelEntry(
                    uuid: uuid,
                    screen: screen,
                    info: info,
                    panel: panel,
                    cgBounds: cgBounds
                )
                entries[uuid] = created
                wireInteraction(created)
                entry = created
            }
            renderEntry(entry, forceRedraw: false)
        }

        for uuid in entries.keys.filter({ !seen.contains($0) }) {
            hiddenDisplays.remove(uuid)
            menuRevealedDisplays.remove(uuid)
            hover.remove(uuid: uuid)
            if let entry = entries.removeValue(forKey: uuid) {
                entry.panel.orderBarOut()
            }
        }

        applyVisibility()
        return infos
    }

    // MARK: - Public updates

    /// Stores resolved config/theme/appearance and re-renders/repositions all panels.
    func apply(resolved: ResolvedConfig, appearance: ColorAppearance) {
        self.resolved = resolved
        self.appearance = appearance
        for entry in entries.values {
            renderEntry(entry, forceRedraw: true)
        }
        applyVisibility()
    }

    func update(display: DisplayInfo, sections: BarSections, errorBadge: String?) {
        guard let entry = entries[display.uuid] else { return }
        let unchanged = entry.info == display && entry.sections == sections && entry.errorBadge == errorBadge
        entry.info = display
        entry.sections = sections
        entry.errorBadge = errorBadge
        // Non-main panels (`displays = "main"`) and fullscreen-covered panels skip redraws until visible.
        if (resolved?.bar.displays == .main && !entry.info.isMain) || hiddenDisplays.contains(entry.uuid) {
            if !unchanged { entry.needsRender = true }
            return
        }
        guard !unchanged || entry.needsRender else { return }
        renderEntry(entry, forceRedraw: false)
    }

    func setHidden(_ hidden: Bool) {
        isHidden = hidden
        applyVisibility()
    }

    /// Per-display hiding for fullscreen windows (SPEC §4); other displays stay visible.
    func setHiddenDisplays(_ hidden: Set<String>) {
        guard hidden != hiddenDisplays else { return }
        let revealed = hiddenDisplays.subtracting(hidden)
        hiddenDisplays = hidden
        let onlyMain = resolved?.bar.displays == .main
        for uuid in revealed {
            guard let entry = entries[uuid], entry.needsRender, !onlyMain || entry.info.isMain else { continue }
            renderEntry(entry, forceRedraw: false)
        }
        applyVisibility()
    }

    /// Screen frame of one display, so popup hosts open on the module's own screen.
    func screenFrame(for display: DisplayInfo) -> CGRect? {
        entries[display.uuid]?.screen.frame
    }

    /// Current bar height, for popup placement under the bar.
    var barHeight: Double { currentBarHeight }

    /// Each display's bounds in the window server's global top-left coordinate space.
    var displayFootprints: [DisplayFootprint] {
        entries.values.compactMap { entry in
            guard entry.cgBounds.width > 0, entry.cgBounds.height > 0 else { return nil }
            return DisplayFootprint(id: entry.uuid, bounds: entry.cgBounds)
        }
    }

    // MARK: - Rendering

    private var currentBarHeight: Double {
        resolved?.bar.height ?? BarConfig().height
    }

    func applyVisibility() {
        let onlyMain = resolved?.bar.displays == .main
        for entry in entries.values {
            let enabled = !isHidden && (!onlyMain || entry.info.isMain)
            let covered = hiddenDisplays.contains(entry.uuid)
            if !enabled || covered { hover.dismiss(uuid: entry.uuid) }
            if enabled {
                let targetAlpha: CGFloat = covered ? 0 : 1
                if entry.panel.barAlpha != targetAlpha { entry.panel.barAlpha = targetAlpha }
                if !entry.isOrderedFront || (!covered && !entry.panel.isOnActiveSpace) {
                    if entry.isOrderedFront { entry.panel.orderBarOut() }
                    entry.panel.orderBarFrontRegardless()
                    entry.isOrderedFront = true
                }
                if covered { clearInteractionState(entry) }
            } else if entry.isOrderedFront {
                entry.panel.orderBarOut()
                entry.isOrderedFront = false
                clearInteractionState(entry)
            }
        }
    }

    private func applyPanelFrame(_ entry: PanelEntry) {
        let frame = Self.panelFrame(for: entry.screen, barHeight: currentBarHeight)
        entry.panel.applyFrame(frame)
    }

    /// Per-display fade under the native menu bar (SPEC §14.3).
    func setMenuRevealedDisplays(_ revealed: Set<String>) {
        guard revealed != menuRevealedDisplays else { return }
        menuRevealedDisplays = revealed
        for entry in entries.values {
            let shown = revealed.contains(entry.uuid)
            entry.panel.setMenuRevealed(shown)
            if shown { clearInteractionState(entry) }
        }
    }

    private func renderEntry(_ entry: PanelEntry, forceRedraw: Bool) {
        applyPanelFrame(entry)
        guard let resolved else { return }
        entry.needsRender = false

        let bar = resolved.bar
        let pill = resolved.pill
        let tokens = resolved.theme.tokens
        let screen = entry.screen
        let screenFrame = screen.frame
        let barWidth = Double(screenFrame.width)
        let barHeight = bar.height
        let scale = Double(screen.backingScaleFactor)
        let scaleChanged = entry.contentScale != scale
        entry.contentScale = scale
        let redrawAll = forceRedraw || scaleChanged

        entry.panel.applyBackdrop(blur: bar.blur && bar.style == .solid, dark: appearance == .dark)
        let root = entry.panel.rootLayer
        let rootSize = CGSize(width: barWidth, height: barHeight)
        let rootDraw: RootDrawState? = bar.style == .solid
            ? RootDrawState(color: tokens.barBg.resolve(appearance), hairline: tokens.barBorder.resolve(appearance),
                            hairlineWidth: 1 / scale, width: barWidth, height: barHeight)
            : nil

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if root.contentsScale != CGFloat(scale) { root.contentsScale = CGFloat(scale) }
        if root.bounds.size != rootSize { root.frame = CGRect(origin: .zero, size: rootSize) }
        if entry.rootDraw != rootDraw {
            entry.rootDraw = rootDraw
            if let rootDraw {
                root.render = { context in
                    context.saveGState()
                    context.setFillColor(makeBarCGColor(rootDraw.color))
                    context.fill(CGRect(x: 0, y: 0, width: rootDraw.width, height: rootDraw.height))
                    if rootDraw.hairline.a > 0 {
                        context.setFillColor(makeBarCGColor(rootDraw.hairline))
                        context.fill(CGRect(x: 0, y: 0, width: rootDraw.width, height: rootDraw.hairlineWidth))
                    }
                    context.restoreGState()
                }
            } else {
                root.render = nil
            }
            root.setNeedsDisplay()
        }
        CATransaction.commit()

        let geometry = Self.barGeometry(
            for: screen,
            simulateNotch: Snapshot.request?.simulateNotch == true
        )
        let laidOut = BarLayout.layoutBar(
            sections: entry.sections, errorBadge: entry.errorBadge,
            bar: bar, pill: pill, resolved: resolved, geometry: geometry, text: textRenderer
        )
        ensureDecorationLayers(entry: entry)
        let hoverFont = ResolvedFont(name: bar.font, size: bar.fontSize, weight: bar.fontWeight)
        hover.update(uuid: entry.uuid, panel: entry.panel, screen: entry.screen, laidOut: laidOut,
                     tokens: tokens, appearance: appearance, font: hoverFont)
        diffLayers(entry: entry, laidOut: laidOut, bar: bar, pill: pill, tokens: tokens, scale: scale, redrawAll: redrawAll)
        updateInteractionGeometry(entry: entry, laidOut: laidOut, bar: bar, pill: pill, tokens: tokens, scale: scale)
    }

    private func diffLayers(
        entry: PanelEntry, laidOut: [LaidOutPill], bar: BarConfig, pill: PillConfig,
        tokens: ThemeTokens, scale: Double, redrawAll: Bool
    ) {
        let root = entry.panel.rootLayer
        let newKeys = Set(laidOut.map(\.model.key))

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for key in entry.layers.keys.filter({ !newKeys.contains($0) }) {
            entry.layers.removeValue(forKey: key)?.removeFromSuperlayer()
            entry.models.removeValue(forKey: key)
        }

        for item in laidOut {
            let key = item.model.key
            let layer: SlotLayer
            let isNew: Bool
            if let existing = entry.layers[key] {
                layer = existing
                isNew = false
            } else {
                let created = SlotLayer()
                created.contentsScale = CGFloat(scale)
                created.isOpaque = false
                created.masksToBounds = false
                root.addSublayer(created)
                entry.layers[key] = created
                layer = created
                isNew = true
                if Self.motionEnabled {
                    created.add(Self.makeAppearFade(), forKey: "appear")
                }
            }

            if isNew || redrawAll {
                applyPillStyle(layer: layer, barStyle: bar.style, item: item, tokens: tokens, appearance: appearance, scale: scale)
            }

            let s = CGFloat(max(scale, 1))
            let targetFrame = CGRect(
                x: (item.frame.origin.x * s).rounded() / s,
                y: (item.frame.origin.y * s).rounded() / s,
                width: ceil(item.frame.width * s) / s,
                height: ceil(item.frame.height * s) / s
            )
            let previousSize = layer.bounds.size
            if layer.frame != targetFrame { layer.frame = targetFrame }
            let sizeChanged = previousSize != targetFrame.size
            let elementsChanged = entry.models[key]?.elements != item.model.elements

            if isNew || redrawAll || elementsChanged || sizeChanged {
                let painter = ElementPainter(
                    text: textRenderer, icons: iconCache, appearance: appearance,
                    fontWeight: bar.fontWeight, scale: scale,
                    pillHeight: Double(targetFrame.height), pillRadius: pill.radius
                )
                let elements = item.elements
                layer.render = { context in painter.draw(elements: elements, in: context) }
                layer.setNeedsDisplay()
            }
            entry.models[key] = item.model
        }

        CATransaction.commit()
    }

    private func applyPillStyle(
        layer: SlotLayer, barStyle: BarStyle, item: LaidOutPill,
        tokens: ThemeTokens, appearance: ColorAppearance, scale: Double
    ) {
        if layer.contentsScale != CGFloat(scale) { layer.contentsScale = CGFloat(scale) }
        layer.isOpaque = false
        layer.masksToBounds = false
        switch barStyle {
        case .pills:
            // The active workspace capsule is its own layer behind the chips; keep the
            // workspaces pill transparent in pills style so that capsule stays visible.
            if item.model.modules.contains("workspaces") {
                layer.backgroundColor = CGColor.clear
                layer.cornerRadius = 0
                layer.borderWidth = 0
                layer.borderColor = nil
            } else {
                layer.backgroundColor = makeBarCGColor(tokens.pillBg.resolve(appearance))
                layer.cornerRadius = item.cornerRadius
                layer.borderWidth = item.border ? 1 / scale : 0
                layer.borderColor = item.border ? makeBarCGColor(tokens.pillBorder.resolve(appearance)) : nil
            }
        case .solid, .none:
            layer.backgroundColor = CGColor.clear
            layer.cornerRadius = 0
            layer.borderWidth = 0
            layer.borderColor = nil
        }
    }

    // MARK: - Snapshot

    struct SnapshotImage {
        let displayName: String
        let screen: NSScreen
        let appearance: ColorAppearance
        let scale: Double
        let image: CGImage
        let blur: Bool // window server draws the blur; snapshots approximate it with a tint
        let simulatedNotch: Bool
    }

    /// Renders each display's layer tree into an image without the window server.
    func snapshotImages() -> [SnapshotImage] {
        let ordered = entries.values.sorted { $0.info.isMain && !$1.info.isMain }
        return ordered.compactMap { entry in
            let root = entry.panel.rootLayer
            let scale = Double(entry.screen.backingScaleFactor)
            let width = Int((Double(root.bounds.width) * scale).rounded())
            let height = Int((Double(root.bounds.height) * scale).rounded())
            guard width > 0, height > 0,
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return nil }
            context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
            Self.displayTree(root)
            root.render(in: context)
            guard let image = context.makeImage() else { return nil }
            let blur = (resolved?.bar.blur ?? false) && resolved?.bar.style == .solid
            return SnapshotImage(
                displayName: entry.info.name, screen: entry.screen, appearance: appearance,
                scale: scale, image: image, blur: blur,
                simulatedNotch: Snapshot.request?.simulateNotch == true
            )
        }
    }

    private static func displayTree(_ layer: CALayer) { layer.displayIfNeeded(); layer.sublayers?.forEach(displayTree) }
}
