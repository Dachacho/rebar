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

        let ids = visibleIDs(cfg: cfg, snapshot: snapshot, order: context.state.workspaceOrder)
        let error = snapshot.lastError
        guard !ids.isEmpty || error != nil || snapshot.paused else { return [] }

        let occupied = Dictionary(
            snapshot.occupied.map { ($0.id, $0.apps) },
            uniquingKeysWith: { first, _ in first }
        )
        let chips = ids.map { id in
            makeChip(id: id, apps: occupied[id] ?? [], cfg: cfg, style: style, snapshot: snapshot, ctx: context)
        }

        // Every chip reserves the capsule's padding and its own icons whether or not it is
        // active, so switching moves only the highlight, never a target (decision 59).
        var elements = chips
        // Spaceman error: a danger dot after the last chip; hovering shows the message.
        if let error, !error.isEmpty {
            elements.append(
                RenderElement(.dot(size: 6, color: context.tokens.danger), tooltip: error)
            )
        }
        // Paused: faint pause.fill at the end of the workspaces module.
        if snapshot.paused {
            elements.append(
                RenderElement(.symbol("pause.fill", size: style.iconSize, color: context.tokens.textFaint), weight: style.weight)
            )
        }
        return ModuleSupport.wrap(elements, style: style, ctx: context)
    }

    // MARK: - Workspace selection

    private static func visibleIDs(cfg: WorkspacesConfig, snapshot: WorkspaceSnapshot, order: [WorkspaceID]) -> [String] {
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
        // Spaceman's listing order: `workspace_order` first, then the rest naturally.
        let listed = order.filter { ids.remove($0) != nil }
        return listed + ids.sorted(by: naturalOrder)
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

    static let chipPadding = 6.0
    private static let inactiveIconOpacity = 0.7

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

        let wantsIcons = cfg.appIcons == .all || (cfg.appIcons == .active && activeHere)
        let icons = wantsIcons && !ctx.state.privacyMode ? apps.prefix(cfg.maxIcons) : []
        // Without icons (privacy, an empty workspace) the id always shows: no blank targets.
        let showsLabel = cfg.label == .id || icons.isEmpty

        var children: [RenderElement] = []
        if showsLabel {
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
        for app in icons {
            children.append(RenderElement(
                .appIcon(pid: app.pid, size: style.iconSize), opacity: activeHere && !paused ? 1 : inactiveIconOpacity
            ))
        }
        // The active capsule is drawn by the renderer as its own layer behind the chips
        // (SPEC §14.1 capsule glide); the chip carries only its content and identity.
        let selected = activeHere && !paused
        return RenderElement(
            .chip(
                children,
                background: nil,
                cornerRadius: ctx.resolved.pill.radius,
                paddingX: chipPadding
            ),
            // An outline without a fill: visible right now, but on another display.
            rim: activeElsewhere && !activeHere && !paused ? ctx.tokens.pillBorder : nil,
            workspaceChip: WorkspaceChipMarker(id: id, isActive: selected)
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
