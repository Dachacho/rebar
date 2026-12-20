import Foundation

/// `rebar config path | show | check [path]` (SPEC §6, §8).
enum ConfigCommand {
    static let helpText = """
    USAGE
      rebar config path           print the config file path
      rebar config show           print the effective config as TOML
      rebar config check [path]   validate a config file (default: the active config)
    """

    static func run(_ arguments: [String]) -> Int32 {
        guard let subcommand = arguments.first else {
            return CLIUsage.error("config requires a subcommand: path | show | check [path]")
        }
        let rest = Array(arguments.dropFirst())
        switch subcommand {
        case "path":
            guard rest.isEmpty else {
                return CLIUsage.error("config path takes no arguments")
            }
            CLIOutput.out(RebarPaths.configDisplayPath)
            return 0
        case "show":
            guard rest.isEmpty else {
                return CLIUsage.error("config show takes no arguments")
            }
            return show()
        case "check":
            guard rest.count <= 1 else {
                return CLIUsage.error("config check takes at most one path")
            }
            return check(explicitPath: rest.first)
        case "-h", "--help":
            CLIOutput.out(helpText)
            return 0
        default:
            return CLIUsage.error("unknown config subcommand '\(subcommand)' (expected path | show | check [path])")
        }
    }

    /// Loads the active config (missing file → defaults) and prints it as TOML.
    static func show() -> Int32 {
        do {
            let config = try ConfigLoader.load(path: RebarPaths.configURL)
            CLIOutput.out(ConfigSerializer.toTOML(config))
            return 0
        } catch {
            CLIOutput.err(error.description)
            return 1
        }
    }

    /// Validates an explicit file or the active config; prints `ok <path>` on success.
    ///
    /// `ConfigLoader.load` treats a missing file as defaults, so an explicit path is checked
    /// for existence first: `rebar config check /typo.toml` must fail, not report defaults.
    static func check(explicitPath: String?) -> Int32 {
        let resolved = resolvedPath(explicitPath)
        if explicitPath != nil, !FileManager.default.fileExists(atPath: resolved.url.path) {
            CLIOutput.err("\(resolved.url.path): no such file")
            return 1
        }
        do {
            _ = try ConfigLoader.load(path: resolved.url)
            CLIOutput.out("ok \(resolved.display)")
            return 0
        } catch {
            CLIOutput.err(error.description)
            return 1
        }
    }

    private static func resolvedPath(_ explicitPath: String?) -> (url: URL, display: String) {
        guard let explicitPath else {
            return (RebarPaths.configURL, RebarPaths.configDisplayPath)
        }
        let expanded = (explicitPath as NSString).expandingTildeInPath
        return (URL(fileURLWithPath: expanded), explicitPath)
    }
}
