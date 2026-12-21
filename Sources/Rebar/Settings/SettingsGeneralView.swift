import AppKit
import Foundation

/// General: theme and appearance, launch at login, the config file, and a status card
/// built from `rebar doctor`'s checks.
@MainActor
final class SettingsGeneralPage: SettingsPage {
    private weak var model: SettingsConfigModel?
    private let loginSwitch = NSSwitch()
    private var themePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private var themeNames: [String] = []
    private var statusCard: SettingsCard?
    private var doctorTask: Task<Void, Never>?

    init(model: SettingsConfigModel) {
        self.model = model
        super.init(model: model, title: "General")

        addSection("Look", rows: [
            SettingsRow("Theme", control: makeThemePopup()),
            SettingsRow("Appearance", control: binder.choice(
                ["appearance"], [("auto", "Auto"), ("dark", "Dark"), ("light", "Light")], segmented: true
            )),
        ])

        loginSwitch.controlSize = .small
        let loginTarget = ClosureTarget { [weak self] in self?.toggleLogin() }
        binder.retain(loginTarget)
        loginSwitch.target = loginTarget
        loginSwitch.action = #selector(ClosureTarget.fire)
        addSection("Startup", rows: [
            SettingsRow("Launch at login", control: loginSwitch),
        ])

        let fileButtons = SettingsControlGroup([
            binder.button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([RebarPaths.configURL]) },
            binder.button("Open") { NSWorkspace.shared.open(RebarPaths.configURL) },
        ])
        addSection("Config file", rows: [
            SettingsRow("config.toml", description: Self.displayPath(RebarPaths.configURL), control: fileButtons),
        ])
        addCaption("Every change here is written to config.toml and keeps your comments. Edits in the file show up here.")

        statusCard = addSection("Status", rows: [SettingsRow("Checking…", control: nil)])
        binder.onRefresh { [weak self] in self?.refreshDynamic() }
        runDoctor()
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        doctorTask?.cancel()
    }

    // MARK: - Theme

    private func makeThemePopup() -> NSPopUpButton {
        SettingsControlSize.fix(themePopup, width: SettingsMetrics.popupW, height: 24)
        let target = ClosureTarget { [weak self] in
            guard let self, self.themeNames.indices.contains(self.themePopup.indexOfSelectedItem) else { return }
            self.model?.setString(["theme"], value: self.themeNames[self.themePopup.indexOfSelectedItem])
        }
        binder.retain(target)
        themePopup.target = target
        themePopup.action = #selector(ClosureTarget.fire)
        return themePopup
    }

    private func refreshDynamic() {
        guard let model else { return }
        let custom = model.config.themes.keys.filter { !ConfigSchema.builtInThemes.contains($0) }.sorted()
        let names = ["opencode", "system", "carbonfox"] + custom
        if names != themeNames {
            themeNames = names
            themePopup.removeAllItems()
            themePopup.addItems(withTitles: names.map(Self.themeTitle))
        }
        if let index = themeNames.firstIndex(of: model.config.theme) { themePopup.selectItem(at: index) }
        loginSwitch.state = FileManager.default.fileExists(atPath: RebarPaths.launchAgentURL.path) ? .on : .off
    }

    static func themeTitle(_ name: String) -> String {
        switch name {
        case "opencode": "OpenCode"
        case "system": "System"
        case "carbonfox": "Carbonfox"
        default: name
        }
    }

    // MARK: - Login and status

    private func toggleLogin() {
        _ = loginSwitch.state == .on ? ServiceCommand.install() : ServiceCommand.uninstall()
        refreshDynamic()
    }

    private func runDoctor() {
        doctorTask?.cancel()
        doctorTask = Task { @MainActor [weak self] in
            let checks = await Task.detached(priority: .utility) { DoctorCommand.evaluate() }.value
            guard let self, !Task.isCancelled else { return }
            self.statusCard?.setRows(checks.map(Self.statusRow))
            self.relayout()
        }
    }

    private static func statusRow(_ check: DoctorCommand.Check) -> NSView {
        SettingsRow(statusTitle(check.name), description: check.detail, control: SettingsStatusDot(check.status))
    }

    private static func statusTitle(_ name: String) -> String {
        switch name {
        case "config": "Config file"
        case "spaceman": "Spaceman"
        case "gaps.top": "Room for the bar"
        case "menu bar auto-hide": "Menu bar auto-hide"
        case "focus": "Focus"
        case "memory": "Memory"
        default: name.prefix(1).uppercased() + name.dropFirst()
        }
    }

    static func displayPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let directory = url.deletingLastPathComponent().path
        return directory.hasPrefix(home) ? "~" + directory.dropFirst(home.count) : directory
    }
}

/// A status dot (never clickable): success, warning or danger signal at `dot` size.
@MainActor
final class SettingsStatusDot: NSView {
    private let status: DoctorCommand.Check.Status

    init(_ status: DoctorCommand.Check.Status) {
        self.status = status
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        NSSize(width: SettingsMetrics.dot, height: SettingsMetrics.dot)
    }

    override func draw(_ dirtyRect: NSRect) {
        let color: NSColor = switch status {
        case .ok: SettingsPalette.success
        case .warn: SettingsPalette.warning
        case .fail: SettingsPalette.danger
        case .info: SettingsPalette.faint
        }
        color.setFill()
        NSBezierPath(ovalIn: bounds).fill()
    }
}
