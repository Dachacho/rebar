import Foundation

/// `rebar init [--force]` (SPEC §14.10).
enum InitCommand {
    static let helpText = """
    USAGE
      rebar init [--force]   write a fully commented default config
                             (refuses if it exists; --force backs it up to config.toml.bak)
    """

    static func run(_ arguments: [String]) -> Int32 {
        run(arguments, configURL: RebarPaths.configURL, displayPath: RebarPaths.configDisplayPath)
    }

    /// Testable form: writes to `configURL` instead of the process environment's config path.
    static func run(_ arguments: [String], configURL: URL, displayPath: String) -> Int32 {
        var force = false
        for argument in arguments {
            switch argument {
            case "--force":
                force = true
            case "-h", "--help":
                CLIOutput.out(helpText)
                return 0
            default:
                return CLIUsage.error("unknown init argument '\(argument)'")
            }
        }
        do {
            let outcome = try ConfigInit.install(at: configURL, force: force)
            switch outcome {
            case .created:
                CLIOutput.out("wrote \(displayPath)")
            case .replaced(let backup):
                CLIOutput.out("wrote \(displayPath) (backup: \(backup.path))")
            }
            return 0
        } catch {
            CLIOutput.err("rebar: \(error)")
            return 1
        }
    }
}
