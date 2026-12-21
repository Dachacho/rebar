import Darwin
import Foundation

/// `rebar service install|uninstall|status`: login item via LaunchAgent (SPEC §8, §9).
enum ServiceCommand {
    static let label = "com.rebar.bar"

    static func run(_ arguments: [String]) -> Int32 {
        guard let subcommand = arguments.first else {
            return CLIUsage.error("service requires a subcommand: install | uninstall | status")
        }
        let rest = Array(arguments.dropFirst())
        switch subcommand {
        case "install":
            guard rest.isEmpty else { return CLIUsage.error("service install takes no arguments") }
            return install()
        case "uninstall":
            guard rest.isEmpty else { return CLIUsage.error("service uninstall takes no arguments") }
            return uninstall()
        case "status":
            guard rest.isEmpty else { return CLIUsage.error("service status takes no arguments") }
            return status()
        default:
            return CLIUsage.error("unknown service subcommand '\(subcommand)' (expected install | uninstall | status)")
        }
    }

    static func install() -> Int32 {
        let plistURL = RebarPaths.launchAgentURL
        let executable = stablePath(currentExecutablePath())
        guard writePlist(to: plistURL, executable: executable) else { return 1 }
        CLIOutput.out("plist: \(plistURL.path)")

        // A previous copy may be loaded; unload it first. Failure just means it was not loaded.
        _ = LaunchCtl.run(["bootout", LaunchCtl.serviceTarget])

        var result = LaunchCtl.run(["bootstrap", LaunchCtl.domainTarget, plistURL.path])
        var attempt = 1
        while result.status != 0 && attempt < 3 {
            // bootout can still be settling; give launchd a moment before retrying.
            Thread.sleep(forTimeInterval: 0.3)
            result = LaunchCtl.run(["bootstrap", LaunchCtl.domainTarget, plistURL.path])
            attempt += 1
        }
        guard result.status == 0 else {
            let detail = result.output.isEmpty ? "exit \(result.status)" : result.output
            CLIOutput.err("launchctl bootstrap failed: \(detail)")
            return 1
        }
        CLIOutput.out("installed \(label) -> \(executable)")
        return 0
    }

    static func uninstall() -> Int32 {
        let plistURL = RebarPaths.launchAgentURL
        _ = LaunchCtl.run(["bootout", LaunchCtl.serviceTarget])
        if FileManager.default.fileExists(atPath: plistURL.path) {
            do {
                try FileManager.default.removeItem(at: plistURL)
            } catch {
                CLIOutput.err("cannot remove \(plistURL.path): \(error.localizedDescription)")
                return 1
            }
        }
        CLIOutput.out("uninstalled \(label)")
        return 0
    }

    static func status() -> Int32 {
        let plistURL = RebarPaths.launchAgentURL
        let installed = FileManager.default.fileExists(atPath: plistURL.path)
        let loaded = LaunchCtl.run(["print", LaunchCtl.serviceTarget]).status == 0
        CLIOutput.out("label:     \(label)")
        CLIOutput.out("installed: \(installed ? "yes" : "no") (\(plistURL.path))")
        CLIOutput.out("running:   \(loaded ? "yes" : "no")")
        return installed && loaded ? 0 : 1
    }

    /// LaunchAgent property list (SPEC §8: LaunchAgent, interactive, Aqua session, starts at login).
    static func plistDictionary(executable: String) -> [String: Any] {
        [
            "Label": label,
            "ProgramArguments": [executable],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
        ]
    }

    static func writePlist(to url: URL, executable: String) -> Bool {
        do {
            let data = try PropertyListSerialization.data(
                fromPropertyList: plistDictionary(executable: executable),
                format: .xml,
                options: 0
            )
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            CLIOutput.err("cannot write \(url.path): \(error.localizedDescription)")
            return false
        }
    }

    /// Homebrew installs into `<prefix>/Cellar/rebar/<version>/` and deletes old versions on
    /// upgrade, so the login item has to use the `<prefix>/opt/rebar` link instead.
    static func stablePath(
        _ executable: String,
        exists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> String {
        let parts = executable.components(separatedBy: "/Cellar/")
        guard parts.count == 2 else { return executable }
        let inner = parts[1].split(separator: "/")
        guard inner.count > 2 else { return executable }
        let linked = ([parts[0], "opt", String(inner[0])] + inner.dropFirst(2).map(String.init)).joined(separator: "/")
        return exists(linked) ? linked : executable
    }

    /// Absolute path of this rebar binary, used for the LaunchAgent's ProgramArguments[0].
    static func currentExecutablePath() -> String {
        if let url = Bundle.main.executableURL, !url.path.isEmpty {
            return URL(fileURLWithPath: url.path).resolvingSymlinksInPath().path
        }
        let raw = CommandLine.arguments.first ?? "rebar"
        return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
            .standardizedFileURL
            .resolvingSymlinksInPath()
            .path
    }
}
