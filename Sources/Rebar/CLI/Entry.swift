import Foundation

/// Same binary runs the bar and every CLI command (SPEC §8, contract §9).
@main
struct RebarMain {
    @MainActor
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.isEmpty {
            // Declared in App/BarApp.swift by agent 10; runs until terminated.
            runBar()
        }
        let command = arguments[0]
        let rest = Array(arguments.dropFirst())
        let status: Int32
        switch command {
        case "-h", "--help":
            CLIOutput.out(CLIUsage.helpText)
            status = 0
        case "-V", "--version":
            CLIOutput.out(CLIConstants.versionLine)
            status = 0
        case "config":
            status = ConfigCommand.run(rest)
        case "init":
            status = InitCommand.run(rest)
        case "reload":
            status = ReloadCommand.run(rest)
        case "privacy":
            status = PrivacyCommand.run(rest)
        case "doctor":
            status = DoctorCommand.run(rest)
        case "bench":
            status = BenchCommand.run(rest)
        case "snapshot":
            status = Snapshot.run(rest)
        case "service":
            status = ServiceCommand.run(rest)
        case "settings":
            status = SettingsCommand.run(rest)
        case "set":
            status = await ControlCommands.runSet(rest)
        case "get":
            status = await ControlCommands.runGet(rest)
        default:
            CLIOutput.err("rebar: unknown command '\(command)'")
            CLIOutput.err("Run 'rebar --help' for usage.")
            status = 2
        }
        exit(status)
    }
}
