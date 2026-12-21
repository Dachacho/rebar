import Foundation

/// Stdout/stderr helpers. Product code never uses `print`; the CLI writes straight to the handles.
enum CLIOutput {
    /// Writes `text` to stdout, terminating it with exactly one newline.
    static func out(_ text: String) {
        write(text.hasSuffix("\n") ? text : text + "\n", to: FileHandle.standardOutput)
    }

    static func err(_ text: String) {
        write(text + "\n", to: FileHandle.standardError)
    }

    private static func write(_ text: String, to handle: FileHandle) {
        guard let data = text.data(using: .utf8) else { return }
        try? handle.write(contentsOf: data)
    }
}

/// Shared CLI constants (version, budgets, number formatting).
enum CLIConstants {
    static var version: String { BuildVersion.display }
    static var versionLine: String { BuildVersion.line }
    /// Hard limit from SPEC §10 / AGENTS.md.
    static let memoryBudgetMB = 20.0
    static let cpuBudgetPercent = 0.1
    static let bytesPerMB = 1_000_000.0
    static let benchDefaultSeconds = 60

    static func fixed(_ value: Double, decimals: Int = 2) -> String {
        String(format: "%.\(decimals)f", value)
    }

    /// Integer-looking values print without a fractional part (`44`, not `44.00`).
    static func compact(_ value: Double) -> String {
        if value.isFinite, value == value.rounded(), abs(value) < 1e15 {
            return String(Int(value))
        }
        return fixed(value)
    }
}

/// Usage text and uniform usage-error exit helper.
enum CLIUsage {
    static let helpText = """
    rebar \(CLIConstants.version) - tiny native macOS status bar for spaceman

    USAGE
      rebar                              run the bar (what the login item starts)
      rebar config path                  print the config file path
      rebar config show                  print the effective config as TOML
      rebar config check [path]          validate a config file (default: the active config)
      rebar init [--force]               write a fully commented default config
      rebar reload                       ask the running bar to reload its config
      rebar privacy on|off|toggle|status toggle or read privacy mode in the running bar
      rebar doctor                       check config, spaceman, gaps.top, menu bar auto-hide, memory
      rebar service install|uninstall|status
                                         manage the login item (LaunchAgent com.rebar.bar)
      rebar bench [--spawns] [seconds]   sample memory, CPU and child spawns of the running bar (default 60)
      rebar bench --settings [seconds]   open settings, check <= 40 MB, close and check recovery
      rebar settings                     open the settings window in the running bar
      rebar snapshot [--dark|--light] [--out DIR] [--delay S] [--notch]
                                         render each display's bar to PNG (default ./snapshots)
      rebar set <id> [text=…] [icon=…] [color=…] [hidden=true|false]
                                         push values into a running bar's custom.<id> module
      rebar get <id>                     print the current values of a custom.<id> module
      rebar --help, -h                   show this help
      rebar --version, -V                print the git tag (or release version)

    BUDGETS
      memory <= 20 MB phys_footprint, idle CPU <= 0.1%
      settings window <= 40 MB while open; back to <= 20 MB within 10 s after close
    """

    /// Prints a usage error to stderr and returns exit code 2.
    static func error(_ message: String) -> Int32 {
        CLIOutput.err("rebar: \(message)")
        CLIOutput.err("Run 'rebar --help' for usage.")
        return 2
    }
}
