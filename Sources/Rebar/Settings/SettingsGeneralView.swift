import AppKit
import Foundation

/// General section: login item, open/reveal config, doctor results, version.
@MainActor
final class SettingsGeneralView: SettingsSectionView {
    private weak var model: SettingsConfigModel?
    private let loginCheck = NSButton(checkboxWithTitle: "Start at login (LaunchAgent)", target: nil, action: nil)
    private let doctorText = NSTextView()
    private let doctorScroll = NSScrollView()
    private let versionLabel = NSTextField(labelWithString: CLIConstants.versionLine)
    private var targets: [AnyObject] = []
    private var doctorTask: Task<Void, Never>?

    init(model: SettingsConfigModel) {
        self.model = model
        super.init(frame: .zero)

        addTitle("General")

        let loginTarget = ClosureTarget { [weak self] in self?.toggleLogin() }
        targets.append(loginTarget)
        loginCheck.target = loginTarget
        loginCheck.action = #selector(ClosureTarget.fire)
        addFullWidth(loginCheck)

        let openButton = NSButton(title: "Open config file", target: nil, action: nil)
        let revealButton = NSButton(title: "Reveal in Finder", target: nil, action: nil)
        let openTarget = ClosureTarget {
            NSWorkspace.shared.open(RebarPaths.configURL)
        }
        let revealTarget = ClosureTarget {
            NSWorkspace.shared.activateFileViewerSelecting([RebarPaths.configURL])
        }
        targets.append(openTarget)
        targets.append(revealTarget)
        openButton.target = openTarget
        openButton.action = #selector(ClosureTarget.fire)
        revealButton.target = revealTarget
        revealButton.action = #selector(ClosureTarget.fire)
        openButton.bezelStyle = .rounded
        revealButton.bezelStyle = .rounded
        let fileRow = NSStackView(views: [openButton, revealButton])
        fileRow.orientation = .horizontal
        fileRow.spacing = 8
        addFullWidth(fileRow)

        addTitle("Doctor")
        doctorScroll.borderType = .bezelBorder
        doctorScroll.hasVerticalScroller = true
        doctorScroll.translatesAutoresizingMaskIntoConstraints = false
        doctorScroll.widthAnchor.constraint(equalToConstant: 460).isActive = true
        doctorScroll.heightAnchor.constraint(equalToConstant: 150).isActive = true
        doctorText.isEditable = false
        doctorText.isSelectable = true
        doctorText.drawsBackground = false
        doctorText.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        doctorText.textColor = .labelColor
        doctorText.autoresizingMask = [.width]
        doctorText.textContainerInset = NSSize(width: 4, height: 4)
        doctorScroll.documentView = doctorText
        addFullWidth(doctorScroll)

        let refreshButton = NSButton(title: "Refresh doctor", target: nil, action: nil)
        refreshButton.bezelStyle = .rounded
        let refreshTarget = ClosureTarget { [weak self] in self?.runDoctor() }
        targets.append(refreshTarget)
        refreshButton.target = refreshTarget
        refreshButton.action = #selector(ClosureTarget.fire)
        addFullWidth(refreshButton)

        addTitle("Version")
        versionLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        addFullWidth(versionLabel)

        refreshFromModel()
        finishLayout()
        runDoctor()
    }

    required init?(coder: NSCoder) {
        nil
    }

    deinit {
        doctorTask?.cancel()
    }

    private func toggleLogin() {
        let wantOn = loginCheck.state == .on
        let status = wantOn ? ServiceCommand.install() : ServiceCommand.uninstall()
        if status != 0 {
            loginCheck.state = FileManager.default.fileExists(atPath: RebarPaths.launchAgentURL.path) ? .on : .off
        }
        refreshLoginState()
    }

    private func refreshLoginState() {
        let installed = FileManager.default.fileExists(atPath: RebarPaths.launchAgentURL.path)
        loginCheck.state = installed ? .on : .off
    }

    private func runDoctor() {
        doctorTask?.cancel()
        doctorText.string = "Running doctor…"
        doctorTask = Task { @MainActor [weak self] in
            let checks = await Task.detached(priority: .utility) { DoctorCommand.evaluate() }.value
            guard let self, !Task.isCancelled else { return }
            self.doctorText.string = checks.map(\.line).joined(separator: "\n")
        }
    }

    override func refreshFromModel() {
        refreshLoginState()
        versionLabel.stringValue = CLIConstants.versionLine
    }
}
