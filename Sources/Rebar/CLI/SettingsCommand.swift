import Foundation

/// `rebar settings`: asks the running bar to open its settings window via the
/// §14.7 control socket.
enum SettingsCommand {
    static func run(_ arguments: [String]) -> Int32 {
        if arguments == ["-h"] || arguments == ["--help"] {
            CLIOutput.out("USAGE\n  rebar settings    open the settings window in the running bar")
            return 0
        }
        guard arguments.isEmpty else {
            return CLIUsage.error("settings takes no arguments")
        }
        switch ControlSocketClient.send(.settings) {
        case .success:
            CLIOutput.out("settings requested")
            return 0
        case .failure(let error):
            CLIOutput.err("settings failed: \(error.message)")
            return 1
        }
    }
}
