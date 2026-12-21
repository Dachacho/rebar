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
        guard arguments.isEmpty else {
            return CLIUsage.error("settings takes no arguments")
        }
        SettingsProcess.runWindow()
    }
}
