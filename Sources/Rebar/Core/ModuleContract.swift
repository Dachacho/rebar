import Foundation

// MARK: - Render elements

/// One visual atom inside a pill. Renderers lay elements out left to right.
struct RenderElement: Sendable, Equatable {
    indirect enum Content: Sendable, Equatable {
        case text(String, font: ResolvedFont, color: ColorPair)
        case symbol(String, size: Double, color: ColorPair)
        case glyph(String, font: ResolvedFont, color: ColorPair)
        case appIcon(pid: Int32, size: Double)
        case dot(size: Double, color: ColorPair)
        /// Battery gauge filled to the exact level (0–1), with a bolt while charging.
        case battery(level: Double, charging: Bool, size: Double, color: ColorPair, fill: ColorPair)
        case space(Double)
        /// A run of elements drawn over its own rounded background (e.g. active workspace).
        case chip([RenderElement], background: ColorPair?, cornerRadius: Double, paddingX: Double)
    }

    var content: Content
    /// Optional rounded background behind this single element.
    var background: ColorPair?
    var cornerRadius: Double?
    var horizontalPadding: Double?
    /// Hairline ring drawn around a chip's background (`pill_rim`).
    var rim: ColorPair?
    /// SF Symbol weight; `nil` uses the bar's weight.
    var weight: FontWeight?
    /// Fades an app icon (workspaces you are not on). 1 = full.
    var opacity: Double = 1
    /// Hover message (SPEC §14.2 error dot). `nil` means no hover target.
    var tooltip: String?
    /// Workspace chip metadata for hit-testing and the separate active capsule layer.
    var workspaceChip: WorkspaceChipMarker?

    init(
        _ content: Content,
        background: ColorPair? = nil,
        cornerRadius: Double? = nil,
        horizontalPadding: Double? = nil,
        rim: ColorPair? = nil,
        opacity: Double = 1,
        weight: FontWeight? = nil,
        tooltip: String? = nil,
        workspaceChip: WorkspaceChipMarker? = nil
    ) {
        self.content = content
        self.background = background
        self.cornerRadius = cornerRadius
        self.horizontalPadding = horizontalPadding
        self.rim = rim
        self.opacity = opacity
        self.weight = weight
        self.tooltip = tooltip
        self.workspaceChip = workspaceChip
    }
}

/// Identity of a workspace chip inside the workspaces module.
struct WorkspaceChipMarker: Sendable, Equatable {
    var id: String
    /// True only when this chip is the selected capsule on this display (not paused).
    var isActive: Bool
}

// MARK: - Module context

/// Everything a module needs to render; immutable for one frame.
struct ModuleContext: Sendable {
    var config: Config
    var resolved: ResolvedConfig
    var state: BarState
    var now: Date
    var appearance: ColorAppearance
    var display: DisplayInfo
    /// Modules hovered by the pointer on this display (e.g. `settings` hover → `text`).
    var hoveredModules: Set<String> = []

    var tokens: ThemeTokens { resolved.theme.tokens }
    var bar: BarConfig { resolved.bar }
}

/// Pure render function. Returning `[]` hides the module for this frame.
@MainActor
protocol BarModuleRenderer {
    static func render(_ context: ModuleContext) -> [RenderElement]
}

// MARK: - Layout model handed to the renderer

struct PillModel: Sendable, Equatable {
    /// Stable identity used by the renderer to diff and reuse layers.
    var key: String
    var elements: [RenderElement]
    /// Module names grouped into this pill (left to right); drives click/hover actions.
    var modules: [String]

    init(key: String, elements: [RenderElement], modules: [String] = []) {
        self.key = key
        self.elements = elements
        self.modules = modules
    }
}

struct BarSections: Sendable, Equatable {
    var left: [PillModel] = []
    var center: [PillModel] = []
    var right: [PillModel] = []

    init(left: [PillModel] = [], center: [PillModel] = [], right: [PillModel] = []) {
        self.left = left
        self.center = center
        self.right = right
    }
}
