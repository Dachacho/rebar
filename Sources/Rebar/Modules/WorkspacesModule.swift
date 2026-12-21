import Foundation

/// Workspace pills driven by spaceman state (SPEC §5, §6.1).
@MainActor
enum WorkspacesModule: BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement] {
        let cfg = context.config.modules.workspaces
        guard !ModuleSupport.hidden(cfg.common) else { return [] }
        let style = ModuleSupport.style(common: cfg.common, ctx: context)
        let snapshot = context.state.workspace
        guard snapshot.available else {
            let dot = RenderElement(.dot(size: 6, color: context.tokens.textFaint))
            return ModuleSupport.wrap([dot], style: style, ctx: context)
        }

        let ids = visibleIDs(cfg: cfg, snapshot: snapshot)
        let error = snapshot.lastError
        guard !ids.isEmpty || error != nil || snapshot.paused else { return [] }

        let occupied = Dictionary(
            snapshot.occupied.map { ($0.id, $0.apps) },
            uniquingKeysWith: { first, _ in first }
        )
        let chips = ids.map { id in
            makeChip(id: id, apps: occupied[id] ?? [], cfg: cfg, style: style, snapshot: snapshot, ctx: context)
        }

        // One visible gap everywhere: 12 pt between digits and between the active capsule's
        // edge and its neighbours (4 inner gap + 4 space + 4 inner gap). Only the capsule is padded.
        var elements: [RenderElement] = []
        for (index, chip) in chips.enumerated() {
            if index > 0 { elements.append(RenderElement(.space(4))) }
            elements.append(chip)
        }
        // Spaceman error: a danger dot after the last chip; hovering shows the message.
        if let error, !error.isEmpty {
            if !elements.isEmpty { elements.append(RenderElement(.space(4))) }
            elements.append(
                RenderElement(.dot(size: 6, color: context.tokens.danger), tooltip: error)
            )
        }
        // Paused: faint pause.fill at the end of the workspaces module.
        if snapshot.paused {
            if !elements.isEmpty { elements.append(RenderElement(.space(4))) }
            elements.append(
                RenderElement(.symbol("pause.fill", size: style.iconSize, color: context.tokens.textFaint), weight: style.weight)
            )
        }
        return ModuleSupport.wrap(elements, style: style, ctx: context)
    }

    // MARK: - Workspace selection

    private static func visibleIDs(cfg: WorkspacesConfig, snapshot: WorkspaceSnapshot) -> [String] {
        var ids = Set<String>()
        if cfg.show == .all {
            for number in 1...10 {
                ids.insert(String(number))
            }
        } else {
            for entry in snapshot.occupied {
                ids.insert(entry.id)
            }
        }
        for status in snapshot.displays {
            if let active = status.activeWorkspace, !active.isEmpty {
                ids.insert(active)
            }
        }
        for id in cfg.pinned {
            ids.insert(id)
        }
        return ids.sorted(by: naturalOrder)
    }

    /// Numeric IDs `1`–`10` ascending, then named IDs `A`–`Z`.
    private static func naturalOrder(_ lhs: String, _ rhs: String) -> Bool {
        switch (Int(lhs), Int(rhs)) {
        case let (left?, right?):
            return left != right ? left < right : lhs < rhs
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            let left = lhs.uppercased()
            let right = rhs.uppercased()
            return left != right ? left < right : lhs < rhs
        }
    }

    // MARK: - Chip construction

    private static func makeChip(
        id: String,
        apps: [WorkspaceApp],
        cfg: WorkspacesConfig,
        style: ResolvedModuleStyle,
        snapshot: WorkspaceSnapshot,
        ctx: ModuleContext
    ) -> RenderElement {
        let activeHere = isActiveHere(id: id, snapshot: snapshot, displayUUID: ctx.display.uuid)
        let activeElsewhere = isActiveElsewhere(
            id: id,
            snapshot: snapshot,
            displayUUID: ctx.display.uuid
        )
        let paused = snapshot.paused

        var children: [RenderElement] = []
        if cfg.label == .id {
            let color: ColorPair
            if paused {
                color = ctx.tokens.textFaint
            } else if activeHere {
                color = ctx.tokens.accentText
            } else if activeElsewhere {
                color = ctx.tokens.textMuted
            } else {
                color = ctx.tokens.textFaint
            }
            children.append(RenderElement(.text(id, font: style.font, color: color)))
        }
        // Floating focused window: faint square.on.square 10 pt after the label.
        // Layout adds innerGap 4 on both sides of a .space, so .space(2) yields 4+2+4 = 10 pt.
        if snapshot.floating.contains(id) {
            if cfg.label == .id { children.append(RenderElement(.space(2))) }
            children.append(
                RenderElement(.symbol("square.on.square", size: style.iconSize, color: ctx.tokens.textFaint), weight: style.weight)
            )
        }
        let showIcons = !ctx.state.privacyMode && (cfg.appIcons == .all || (cfg.appIcons == .active && activeHere))
        if showIcons, cfg.maxIcons > 0 {
            for app in apps.prefix(cfg.maxIcons) {
                children.append(RenderElement(.appIcon(pid: app.pid, size: style.iconSize)))
            }
        }
        // One accent per screen: the active workspace is a neutral selected capsule with a
        // hairline rim and accent ink, never an accent block (Anomaly's neutral selection).
        let selected = activeHere && !paused
        return RenderElement(
            .chip(
                children,
                background: selected ? ctx.tokens.pillBgSelected : nil,
                cornerRadius: ctx.resolved.pill.radius,
                paddingX: selected ? 6 : 0
            ),
            rim: selected ? ctx.tokens.pillRim : nil
        )
    }

    private static func isActiveHere(
        id: String,
        snapshot: WorkspaceSnapshot,
        displayUUID: String
    ) -> Bool {
        guard let active = snapshot.displays.first(where: { $0.displayUUID == displayUUID })?.activeWorkspace else {
            return false
        }
        return active == id
    }

    private static func isActiveElsewhere(
        id: String,
        snapshot: WorkspaceSnapshot,
        displayUUID: String
    ) -> Bool {
        snapshot.displays.contains { status in
            status.displayUUID != displayUUID && status.activeWorkspace == id
        }
    }
}
