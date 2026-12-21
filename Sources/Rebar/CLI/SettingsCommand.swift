import AppKit
import Foundation

/// `rebar settings`: runs the settings window in this process until it closes
/// (SPEC §14.9, decision 56). A second call brings the open window forward.
enum SettingsCommand {
    @MainActor
    static func run(_ arguments: [String]) -> Int32 {
        if arguments == ["-h"] || arguments == ["--help"] {
            CLIOutput.out("USAGE\n  rebar settings    open the settings window (its own process; closing it exits)")
            return 0
        }
        if arguments.first == "--snap" {
            return snap(Array(arguments.dropFirst()))
        }
        guard arguments.isEmpty else {
            return CLIUsage.error("settings takes no arguments")
        }
        SettingsProcess.runWindow()
    }

    /// `rebar settings --snap DIR [CONFIG]`: every section, dark and light, as PNGs. Reads the real
    /// config but never writes it (no edits are made) and never shows a window.
    @MainActor
    private static func snap(_ arguments: [String]) -> Int32 {
        guard (1...2).contains(arguments.count) else { return CLIUsage.error("settings --snap DIR [CONFIG]") }
        let directory = URL(fileURLWithPath: arguments[0], isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        _ = NSApplication.shared
        let path = arguments.count == 2 ? URL(fileURLWithPath: arguments[1]) : RebarPaths.configURL
        let controller = SettingsWindowController(path: path, watchingEnabled: false)
        var count = 0
        for (name, suffix) in [(NSAppearance.Name.darkAqua, "dark"), (.aqua, "light")] {
            guard let appearance = NSAppearance(named: name) else { continue }
            let urls = controller.snapshotSections(appearance: appearance, into: directory, suffix: suffix)
            urls.forEach { CLIOutput.out($0.path) }
            count += urls.count
        }
        controller.model.stop()
        return count > 0 ? 0 : 1
    }
}
