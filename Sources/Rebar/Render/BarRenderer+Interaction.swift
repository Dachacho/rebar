import AppKit
import QuartzCore

private func interactionCGColor(_ c: RGBA) -> CGColor {
    CGColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: CGFloat(c.a))
}

extension BarRenderer {
    // MARK: - Wiring

    func wireInteraction(_ entry: PanelEntry) {
        guard !entry.interactionWired else { return }
        entry.interactionWired = true
        let uuid = entry.uuid
        let view = entry.panel.interactionView
        view.onMouseDown = { [weak self] point in self?.handleMouseDown(uuid: uuid, point: point) }
        view.onMouseDragged = { [weak self] point in self?.handleMouseDragged(uuid: uuid, point: point) }
        view.onMouseUp = { [weak self] point in self?.handleMouseUp(uuid: uuid, point: point) }
        view.onMouseMoved = { [weak self] point in self?.handleMouseMoved(uuid: uuid, point: point) }
        view.onRightMouseDown = { [weak self] event in self?.handleRightClick(uuid: uuid, event: event) }
        view.onScrollWheel = { [weak self] event in self?.handleScroll(uuid: uuid, event: event) }
    }

    // MARK: - Mouse events

    private func handleMouseDown(uuid: String, point: CGPoint) {
        guard let entry = entries[uuid], isInteractive(entry) else { return }
        let region = hitRegion(at: point, in: entry)
        entry.pressedRegion = region
        entry.hoveredRegion = region
        updateHoverHighlight(entry)
        notifyHoverChange(entry)
    }

    private func handleMouseDragged(uuid: String, point: CGPoint) {
        guard let entry = entries[uuid], isInteractive(entry) else { return }
        if let pressed = entry.pressedRegion, !pressed.rect.contains(point) {
            entry.pressedRegion = nil
            updateHoverHighlight(entry)
        }
        updateHoveredRegion(entry, point: point)
    }

    private func handleMouseUp(uuid: String, point: CGPoint) {
        guard let entry = entries[uuid], isInteractive(entry) else { return }
        let pressed = entry.pressedRegion
        entry.pressedRegion = nil
        updateHoverHighlight(entry)
        updateHoveredRegion(entry, point: point)
        if let pressed, pressed.rect.contains(point), pressed.action != .none {
            onClick?(entry.info, pressed)
        }
    }

    private func handleMouseMoved(uuid: String, point: CGPoint?) {
        guard let entry = entries[uuid] else { return }
        guard let point, isInteractive(entry) else {
            clearInteractionState(entry)
            hover.exit(uuid: uuid)
            return
        }
        hover.handle(uuid: uuid, point: point)
        updateHoveredRegion(entry, point: point)
    }

    private func handleRightClick(uuid: String, event: NSEvent) {
        guard let entry = entries[uuid], isInteractive(entry) else { return }
        onContextMenu?(entry.info, event)
    }

    private func handleScroll(uuid: String, event: NSEvent) {
        guard let entry = entries[uuid], isInteractive(entry) else { return }
        let point = entry.panel.interactionView.convert(event.locationInWindow, from: nil)
        guard entry.scrollRegions.contains(where: { $0.contains(point) }) else { return }
        onScroll?(entry.info, event.scrollingDeltaY, event.isDirectionInvertedFromDevice, event.timestamp)
    }

    func pillHit(display: DisplayInfo, region: BarHitRegion, module: String) -> BarPillHit? {
        guard let entry = entries[display.uuid] else { return nil }
        let barRect = entry.panel.frame
        let local = region.rect
        let moduleRect = CGRect(
            x: barRect.minX + local.minX,
            y: barRect.minY + local.minY,
            width: local.width,
            height: local.height
        )
        return BarPillHit(
            displayUUID: display.uuid,
            module: module,
            moduleRect: moduleRect,
            barRect: barRect,
            screenFrame: entry.screen.frame,
            scale: Double(entry.screen.backingScaleFactor)
        )
    }

    private func isInteractive(_ entry: PanelEntry) -> Bool {
        !hiddenDisplays.contains(entry.uuid) && !menuRevealedDisplays.contains(entry.uuid)
    }

    private func hitRegion(at point: CGPoint, in entry: PanelEntry) -> BarHitRegion? {
        entry.hitRegions.first { $0.action != .none && $0.rect.contains(point) }
    }

    private func updateHoveredRegion(_ entry: PanelEntry, point: CGPoint?) {
        let region = point.flatMap { hitRegion(at: $0, in: entry) }
        guard region != entry.hoveredRegion else { return }
        entry.hoveredRegion = region
        updateHoverHighlight(entry)
        notifyHoverChange(entry)
    }

    func clearInteractionState(_ entry: PanelEntry) {
        guard entry.hoveredRegion != nil || entry.pressedRegion != nil else { return }
        entry.pressedRegion = nil
        entry.hoveredRegion = nil
        updateHoverHighlight(entry)
        notifyHoverChange(entry)
    }

    private func notifyHoverChange(_ entry: PanelEntry) {
        let modules = entry.hoveredRegion?.hoverModules ?? []
        guard entry.hoveredModules != modules else { return }
        entry.hoveredModules = modules
        onHoverChange?(entry.info, modules)
    }

    // MARK: - Decoration layers

    /// Creates the hover capsule and the active-workspace capsule behind all pill layers.
    func ensureDecorationLayers(entry: PanelEntry) {
        guard entry.hoverLayer == nil, entry.capsuleLayer == nil else { return }
        let root = entry.panel.rootLayer
        let hover = CALayer()
        hover.isOpaque = false
        hover.masksToBounds = false
        hover.isHidden = true
        root.addSublayer(hover)
        entry.hoverLayer = hover

        let capsule = CALayer()
        capsule.isOpaque = false
        capsule.masksToBounds = false
        capsule.isHidden = true
        root.addSublayer(capsule)
        entry.capsuleLayer = capsule
    }

    private func updateHoverHighlight(_ entry: PanelEntry) {
        guard let layer = entry.hoverLayer, let resolved else { return }
        let region = entry.pressedRegion ?? entry.hoveredRegion
        guard let region, region.action != .none else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.isHidden = true
            CATransaction.commit()
            return
        }
        let tokens = resolved.theme.tokens
        let color = region.rect.isEmpty ? RGBA.clear : (entry.pressedRegion != nil
            ? tokens.pillBgSelected.resolve(appearance)
            : tokens.pillBg.resolve(appearance))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = Self.pixelRounded(region.rect, scale: entry.contentScale)
        layer.cornerRadius = CGFloat(resolved.pill.radius)
        layer.backgroundColor = interactionCGColor(color)
        layer.isHidden = false
        CATransaction.commit()
    }

    // MARK: - Geometry + capsule glide

    func updateInteractionGeometry(
        entry: PanelEntry, laidOut: [LaidOutPill], bar: BarConfig, pill: PillConfig,
        tokens: ThemeTokens, scale: Double
    ) {
        guard let config = resolved?.config else { return }
        let chipAction = ClickActionResolver.workspaceChipAction(config: config)
        var chipRegions: [BarHitRegion] = []
        var pillRegions: [BarHitRegion] = []
        var scrollRects: [CGRect] = []
        var chipIDs: [String] = []
        var activeID: String?
        var activeRect: CGRect?

        for item in laidOut {
            let modules = item.model.modules
            if modules.contains("workspaces") { scrollRects.append(item.frame) }
            for chip in Self.flatten(item.elements) {
                guard let marker = chip.element.workspaceChip else { continue }
                chipIDs.append(marker.id)
                let rect = CGRect(
                    x: item.frame.minX + chip.x,
                    y: item.frame.minY,
                    width: chip.width,
                    height: item.frame.height
                )
                if marker.isActive {
                    activeID = marker.id
                    activeRect = rect
                }
                if chipAction != .none {
                    chipRegions.append(BarHitRegion(
                        kind: .workspaceChip(id: marker.id),
                        rect: marker.isActive ? rect : Self.padded(rect, gap: Self.chipGap),
                        action: chipAction,
                        workspaceID: marker.id,
                        hoverModules: []
                    ))
                }
            }
            guard !modules.isEmpty, !modules.contains("workspaces") else { continue }
            if let action = modules.map({ ClickActionResolver.action(for: $0, config: config) })
                .first(where: { $0 != .none }) {
                pillRegions.append(BarHitRegion(
                    kind: .module(modules),
                    rect: bar.style == .pills ? item.frame : Self.padded(item.frame, gap: bar.gap),
                    action: action,
                    workspaceID: nil,
                    hoverModules: Set(modules)
                ))
            }
        }

        entry.scrollRegions = scrollRects
        entry.hitRegions = chipRegions + pillRegions
        updateCapsule(
            entry: entry, activeID: activeID, activeRect: activeRect, chipIDs: chipIDs,
            tokens: tokens, pill: pill, scale: scale
        )

        if let hovered = entry.hoveredRegion, !entry.hitRegions.contains(hovered) {
            entry.hoveredRegion = nil
            if !entry.hoveredModules.isEmpty {
                entry.hoveredModules = []
                let display = entry.info
                Task { @MainActor [weak self] in self?.onHoverChange?(display, []) }
            }
        }
        if let pressed = entry.pressedRegion, !entry.hitRegions.contains(pressed) {
            entry.pressedRegion = nil
        }
        if let hover = entry.hoverLayer { hover.contentsScale = CGFloat(scale) }
        if let capsule = entry.capsuleLayer { capsule.contentsScale = CGFloat(scale) }
        updateHoverHighlight(entry)
    }

    private func updateCapsule(
        entry: PanelEntry, activeID: String?, activeRect: CGRect?, chipIDs: [String],
        tokens: ThemeTokens, pill: PillConfig, scale: Double
    ) {
        guard let capsule = entry.capsuleLayer else { return }
        let previousIDs = entry.capsuleChipIDs
        let previousActive = entry.capsuleChipID
        let wasVisible = entry.capsuleVisible
        let previousFrame = entry.capsuleFrame
        entry.capsuleChipIDs = chipIDs
        entry.capsuleChipID = activeID

        let target = activeRect.map { Self.pixelRounded($0, scale: scale) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        capsule.backgroundColor = interactionCGColor(tokens.pillBgSelected.resolve(appearance))
        capsule.cornerRadius = CGFloat(pill.radius)
        capsule.borderWidth = 1 / CGFloat(max(scale, 1))
        capsule.borderColor = interactionCGColor(tokens.pillRim.resolve(appearance))
        // A short drop lifts an opaque capsule; under a translucent one it would show through.
        let raised = tokens.pillBgSelected.resolve(appearance).a >= 1
        capsule.shadowColor = CGColor.black
        capsule.shadowOpacity = raised ? (appearance == .dark ? 0.4 : 0.12) : 0
        capsule.shadowRadius = 1
        capsule.shadowOffset = CGSize(width: 0, height: -0.5)

        guard let target else {
            capsule.isHidden = true
            capsule.removeAnimation(forKey: "capsulePosition")
            capsule.removeAnimation(forKey: "capsuleBounds")
            entry.capsuleFrame = nil
            entry.capsuleVisible = false
            CATransaction.commit()
            return
        }

        let fromFrame = capsule.presentation()?.frame ?? capsule.frame
        capsule.frame = target
        capsule.isHidden = false
        entry.capsuleFrame = target
        entry.capsuleVisible = true
        CATransaction.commit()

        let rowChanged = previousIDs != nil && previousIDs != chipIDs
        let activeChanged = previousActive != activeID
        let shouldGlide = !Motion.reduceMotion
            && wasVisible
            && previousActive != nil
            && !rowChanged
            && activeChanged
            && previousFrame != target
        capsule.removeAnimation(forKey: "capsulePosition")
        capsule.removeAnimation(forKey: "capsuleBounds")
        guard shouldGlide else { return }
        let position = CABasicAnimation(keyPath: "position")
        position.fromValue = NSValue(point: CGPoint(x: fromFrame.midX, y: fromFrame.midY))
        position.toValue = NSValue(point: CGPoint(x: target.midX, y: target.midY))
        let bounds = CABasicAnimation(keyPath: "bounds")
        bounds.fromValue = NSValue(rect: CGRect(origin: .zero, size: fromFrame.size))
        bounds.toValue = NSValue(rect: CGRect(origin: .zero, size: target.size))
        for animation in [position, bounds] {
            animation.duration = Motion.capsuleDuration
            animation.timingFunction = Motion.capsuleTiming
            let key = animation.keyPath == "position" ? "capsulePosition" : "capsuleBounds"
            capsule.add(animation, forKey: key)
        }
    }

    /// Space between two workspace digits (decision 33).
    static let chipGap = 12.0

    /// Widens a hover/click target into the empty gap beside it (never past the middle), so
    /// the highlight has the active capsule's 6 pt inset instead of touching the text.
    static func padded(_ rect: CGRect, gap: Double) -> CGRect {
        rect.insetBy(dx: -max(0, min(6, gap / 2)), dy: 0)
    }

    private static func flatten(_ elements: [LaidOutElement]) -> [LaidOutElement] {
        var result: [LaidOutElement] = []
        for element in elements {
            result.append(element)
            if !element.children.isEmpty { result.append(contentsOf: flatten(element.children)) }
        }
        return result
    }

    private static func pixelRounded(_ rect: CGRect, scale: Double) -> CGRect {
        let s = CGFloat(max(scale, 1))
        return CGRect(
            x: (rect.origin.x * s).rounded() / s,
            y: (rect.origin.y * s).rounded() / s,
            width: ceil(rect.width * s) / s,
            height: ceil(rect.height * s) / s
        )
    }
}
