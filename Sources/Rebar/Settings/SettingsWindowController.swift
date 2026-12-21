import AppKit
import Foundation

/// Normal titled settings window (SPEC §14.9): 720×520 content, sidebar +
/// content, AppKit only. Built on open and fully released on close by dropping
/// the controller (the bar's `settingsController` is cleared in `onClose`).
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    static let contentSize = NSSize(width: 720, height: 520)
    static let sidebarWidth: CGFloat = 180
    static let sectionNames = ["Look", "Layout", "Modules", "Theme colors", "Rules & privacy", "General"]

    let model: SettingsConfigModel
    let window: NSWindow
    var onClose: (@MainActor () -> Void)?

    private let rootView = NSView()
    private let sidebarScroll = NSScrollView()
    private let sidebarTable = NSTableView()
    private let contentContainer = NSView()
    private let bannerView = NSView()
    private let bannerLabel = NSTextField(labelWithString: "")
    private let bannerButton = NSButton(title: "Open in editor", target: nil, action: nil)
    private var bannerTarget: AnyObject?
    private var sections: [NSView?] = Array(repeating: nil, count: 6)
    private var currentSection = 0

    init(path: URL = RebarPaths.configURL, watchingEnabled: Bool = true, writeDelay: TimeInterval = 0.15) {
        self.model = SettingsConfigModel(path: path, writeDelay: writeDelay, watchingEnabled: watchingEnabled)
        self.window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.contentSize),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        super.init()
        configureWindow()
        buildContent()
        model.onChange = { [weak self] in self?.modelChanged() }
        updateBanner()
        refreshAllSections()
        selectSection(0)
        sidebarTable.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        model.start()
    }

    // MARK: - Window

    private func configureWindow() {
        window.title = "rebar Settings"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.isRestorable = false
        window.contentView = rootView
        window.contentMinSize = Self.contentSize
        window.contentMaxSize = Self.contentSize
        window.center()
    }

    func show() {
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        model.onChange = nil
        model.stop()
        for case let section? in sections {
            (section as? SettingsSectionControl)?.setEditingEnabled(false)
        }
        onClose?()
    }

    // MARK: - Content

    private func buildContent() {
        rootView.frame = NSRect(origin: .zero, size: Self.contentSize)
        rootView.wantsLayer = true

        sidebarTable.headerView = nil
        sidebarTable.rowHeight = 32
        sidebarTable.allowsMultipleSelection = false
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("section"))
        column.resizingMask = .autoresizingMask
        sidebarTable.addTableColumn(column)
        sidebarTable.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        sidebarTable.dataSource = self
        sidebarTable.delegate = self
        sidebarScroll.documentView = sidebarTable
        sidebarScroll.hasVerticalScroller = true
        sidebarScroll.autohidesScrollers = true
        sidebarScroll.drawsBackground = false
        sidebarScroll.borderType = .noBorder
        rootView.addSubview(sidebarScroll)

        rootView.addSubview(contentContainer)

        bannerView.wantsLayer = true
        bannerView.layer?.backgroundColor = NSColor.systemRed.withAlphaComponent(0.12).cgColor
        bannerView.isHidden = true
        bannerLabel.font = .systemFont(ofSize: 12)
        bannerLabel.textColor = .labelColor
        bannerLabel.lineBreakMode = .byTruncatingMiddle
        bannerView.addSubview(bannerLabel)
        let target = ClosureTarget {
            NSWorkspace.shared.open(RebarPaths.configURL)
        }
        bannerTarget = target
        bannerButton.target = target
        bannerButton.action = #selector(ClosureTarget.fire)
        bannerButton.bezelStyle = .rounded
        bannerView.addSubview(bannerButton)
        rootView.addSubview(bannerView)

        // Sections are built lazily when first selected; opening Look must not pay for
        // TextKit/colour-well caches from every other section. Released with the window.
    }

    private func layoutContents() {
        let size = Self.contentSize
        rootView.frame = NSRect(origin: .zero, size: size)
        sidebarScroll.frame = NSRect(x: 0, y: 0, width: Self.sidebarWidth, height: size.height)
        let contentX = Self.sidebarWidth
        let contentWidth = size.width - Self.sidebarWidth
        let bannerHeight: CGFloat = bannerView.isHidden ? 0 : 44
        if !bannerView.isHidden {
            bannerView.frame = NSRect(x: contentX, y: size.height - 44, width: contentWidth, height: 44)
            bannerButton.sizeToFit()
            let buttonWidth = max(100, bannerButton.frame.width + 16)
            bannerButton.frame = NSRect(x: contentWidth - buttonWidth - 12, y: 9, width: buttonWidth, height: 26)
            bannerLabel.frame = NSRect(x: 16, y: 12, width: contentWidth - buttonWidth - 40, height: 20)
        } else {
            bannerView.frame = .zero
        }
        contentContainer.frame = NSRect(x: contentX, y: 0, width: contentWidth, height: size.height - bannerHeight)
        for case let section? in sections {
            section.frame = contentContainer.bounds
            section.needsLayout = true
        }
    }

    // MARK: - Sections

    private func buildSection(_ index: Int) -> NSView? {
        switch index {
        case 0: return SettingsLookView(model: model)
        case 1: return SettingsLayoutView(model: model)
        case 2: return SettingsModulesView(model: model)
        case 3: return SettingsThemeColorsView(model: model)
        case 4: return SettingsRulesView(model: model)
        case 5: return SettingsGeneralView(model: model)
        default: return nil
        }
    }

    private func sectionView(at index: Int) -> NSView? {
        guard index >= 0, index < sections.count else { return nil }
        if let existing = sections[index] { return existing }
        guard let created = buildSection(index) else { return nil }
        created.isHidden = true
        created.frame = contentContainer.bounds
        contentContainer.addSubview(created)
        sections[index] = created
        return created
    }

    private func selectSection(_ index: Int) {
        guard index >= 0, index < sections.count else { return }
        currentSection = index
        let selected = sectionView(at: index)
        for (offset, section) in sections.enumerated() {
            section?.isHidden = offset != index
        }
        (selected as? SettingsSectionControl)?.refreshFromModel()
        (selected as? SettingsSectionControl)?.setEditingEnabled(model.isEditingEnabled)
        selected?.needsLayout = true
        selected?.layoutSubtreeIfNeeded()
        layoutContents()
    }

    private func updateBanner() {
        if let error = model.error {
            bannerView.isHidden = false
            bannerLabel.stringValue = "Invalid config — \(error.description)"
        } else {
            bannerView.isHidden = true
            bannerLabel.stringValue = ""
        }
        layoutContents()
    }

    private func refreshAllSections() {
        for case let section? in sections {
            (section as? SettingsSectionControl)?.setEditingEnabled(model.isEditingEnabled)
            (section as? SettingsSectionControl)?.refreshFromModel()
            section.needsLayout = true
        }
        layoutContents()
    }

    private func modelChanged() {
        updateBanner()
        let enabled = model.isEditingEnabled
        for case let section? in sections {
            (section as? SettingsSectionControl)?.setEditingEnabled(enabled)
        }
        if let section = sections[currentSection] {
            (section as? SettingsSectionControl)?.refreshFromModel()
            section.needsLayout = true
        }
        layoutContents()
    }

    // MARK: - NSTableView (sidebar)

    func numberOfRows(in tableView: NSTableView) -> Int {
        Self.sectionNames.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("sidebarCell")
        let field: NSTextField
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField {
            field = reused
        } else {
            field = NSTextField(labelWithString: "")
            field.identifier = identifier
            field.font = .systemFont(ofSize: 13)
        }
        field.stringValue = Self.sectionNames[row]
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = sidebarTable.selectedRow
        if row >= 0, row < sections.count {
            selectSection(row)
        }
    }
}
