import AppKit
import Foundation

/// The settings window (SPEC §14.9, decision 57), laid out like spaceman's: a deep sidebar
/// and a raised, rounded content panel, 920 × 660 (smallest 860 × 580). Runs inside the
/// short-lived `rebar settings` process (`SettingsProcess`); closing the window ends it.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let sectionNames = ["General", "Bar", "Layout", "Modules", "Colors", "Rules"]
    private static let sectionSymbols = [
        "gearshape", "menubar.rectangle", "rectangle.split.3x1", "square.grid.2x2", "paintpalette", "list.bullet",
    ]

    let model: SettingsConfigModel
    let window: NSWindow
    var onClose: (@MainActor () -> Void)?

    private let ground = SettingsGroundView()
    private let sidebar: SettingsSidebarView
    private let panel = SettingsPanelView()
    private var banner: SettingsBannerView?
    private var pages: [SettingsPage?] = Array(repeating: nil, count: sectionNames.count)
    private var currentPage = 0

    init(path: URL = RebarPaths.configURL, watchingEnabled: Bool = true, writeDelay: TimeInterval = 0.15) {
        self.model = SettingsConfigModel(path: path, writeDelay: writeDelay, watchingEnabled: watchingEnabled)
        self.window = NSWindow(
            contentRect: NSRect(origin: .zero, size: SettingsMetrics.windowSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        let items = zip(Self.sectionNames, Self.sectionSymbols).map { SettingsSidebarView.Item(title: $0, symbol: $1) }
        self.sidebar = SettingsSidebarView(items: items, foot: CLIConstants.versionLine)
        super.init()
        configureWindow()
        sidebar.onSelect = { [weak self] index in self?.selectSection(index) }
        model.onChange = { [weak self] in self?.modelChanged() }
        updateBanner()
        selectSection(0)
        model.start()
    }

    // MARK: - Window

    private func configureWindow() {
        window.title = "rebar Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.isRestorable = false
        // No zoom-in animation: with it, one open in four peaked at 41–42 MB instead of ~26.
        window.animationBehavior = .none
        window.contentMinSize = SettingsMetrics.windowMin
        window.backgroundColor = SettingsPalette.ground
        window.contentView = ground
        ground.addSubview(sidebar)
        ground.addSubview(panel)
        ground.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(groundResized), name: NSView.frameDidChangeNotification, object: ground
        )
        window.center()
    }

    @objc private func groundResized() {
        layoutContents()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        NotificationCenter.default.removeObserver(self)
        model.onChange = nil
        model.stop()
        for case let page? in pages { page.setEditingEnabled(false) }
        onClose?()
    }

    private func layoutContents() {
        let size = ground.bounds.size
        let inset = SettingsMetrics.panelInset
        sidebar.frame = NSRect(x: 0, y: 0, width: SettingsMetrics.sidebarW, height: size.height)
        let panelFrame = NSRect(
            x: SettingsMetrics.sidebarW, y: inset,
            width: size.width - SettingsMetrics.sidebarW - inset, height: size.height - 2 * inset
        )
        panel.frame = panelFrame
        var contentTop: CGFloat = 0
        if let banner {
            banner.frame = NSRect(x: 1, y: 1, width: panelFrame.width - 2, height: SettingsMetrics.rowH)
            contentTop = SettingsMetrics.rowH
        }
        for case let page? in pages {
            page.frame = NSRect(x: 0, y: contentTop + 1, width: panelFrame.width, height: panelFrame.height - contentTop - 2)
        }
    }

    // MARK: - Pages

    private func buildPage(_ index: Int) -> SettingsPage? {
        switch index {
        case 0: SettingsGeneralPage(model: model)
        case 1: SettingsBarPage(model: model)
        case 2: SettingsLayoutPage(model: model)
        case 3: SettingsModulesPage(model: model)
        case 4: SettingsColorsPage(model: model)
        case 5: SettingsRulesPage(model: model)
        default: nil
        }
    }

    /// Pages are built when first shown; opening General doesn't pay for colour wells.
    private func page(at index: Int) -> SettingsPage? {
        guard pages.indices.contains(index) else { return nil }
        if let existing = pages[index] { return existing }
        guard let created = buildPage(index) else { return nil }
        panel.addSubview(created)
        pages[index] = created
        return created
    }

    private func selectSection(_ index: Int) {
        guard pages.indices.contains(index) else { return }
        currentPage = index
        sidebar.select(index)
        let selected = page(at: index)
        for (offset, page) in pages.enumerated() { page?.isHidden = offset != index }
        selected?.refreshFromModel()
        selected?.setEditingEnabled(model.isEditingEnabled)
        layoutContents()
        selected?.layoutSubtreeIfNeeded()
    }

    private func updateBanner() {
        if let error = model.error {
            let view = banner ?? SettingsBannerView { NSWorkspace.shared.open(RebarPaths.configURL) }
            if banner == nil { panel.addSubview(view) }
            view.label.stringValue = "config.toml has an error: \(error.description)"
            banner = view
        } else {
            banner?.removeFromSuperview()
            banner = nil
        }
        layoutContents()
    }

    private func modelChanged() {
        updateBanner()
        for case let page? in pages { page.setEditingEnabled(model.isEditingEnabled) }
        pages[currentPage]?.refreshFromModel()
    }

    // MARK: - Snapshot

    /// Renders each page into a PNG without showing the window (`rebar settings --snap`).
    func snapshotSections(appearance: NSAppearance, into directory: URL, suffix: String) -> [URL] {
        window.appearance = appearance
        var written: [URL] = []
        for index in Self.sectionNames.indices {
            selectSection(index)
            let frameView = ground.superview ?? ground
            frameView.appearance = appearance
            frameView.layoutSubtreeIfNeeded()
            guard let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { continue }
            appearance.performAsCurrentDrawingAppearance {
                frameView.cacheDisplay(in: frameView.bounds, to: rep)
            }
            guard let data = rep.representation(using: .png, properties: [:]) else { continue }
            let name = Self.sectionNames[index].lowercased()
            let url = directory.appending(path: "settings-\(index)-\(name)-\(suffix).png")
            if (try? data.write(to: url)) != nil { written.append(url) }
        }
        return written
    }
}
