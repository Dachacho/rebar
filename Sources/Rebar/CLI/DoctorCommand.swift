import Darwin
import Foundation

/// `rebar doctor`: environment checks, one line per check: `ok|warn|fail  <name>: <detail>`.
/// Exit code is 0 unless at least one check fails.
enum DoctorCommand {
    struct Check: Sendable, Equatable {
        enum Status: String, Sendable {
            case ok
            case warn
            case fail
            case info
        }

        var status: Status
        var name: String
        var detail: String

        var line: String {
            "\(status.rawValue)  \(name): \(detail)"
        }
    }

    static func run(_ arguments: [String]) -> Int32 {
        guard arguments.isEmpty else {
            return CLIUsage.error("doctor takes no arguments")
        }
        let checks = evaluate()
        for check in checks {
            CLIOutput.out(check.line)
        }
        return checks.contains { $0.status == .fail } ? 1 : 0
    }

    static func evaluate() -> [Check] {
        let (config, configCheck) = checkConfig()
        return [
            configCheck,
            checkSpaceman(),
            checkGapsTop(config: config),
            checkMenuBarAutoHide(),
            checkFocus(),
            checkMemory(),
        ]
    }

    // MARK: - Config

    static func checkConfig() -> (Config?, Check) {
        do {
            let config = try ConfigLoader.load(path: RebarPaths.configURL)
            return (
                config,
                Check(status: .ok, name: "config", detail: "\(RebarPaths.configDisplayPath) is valid")
            )
        } catch {
            return (nil, Check(status: .fail, name: "config", detail: error.description))
        }
    }

    // MARK: - Spaceman

    static func checkSpaceman() -> Check {
        let debug = SpacemanClient.send("debug")
        let status = SpacemanClient.send("status")
        switch (debug, status) {
        case (.some, .some):
            return Check(status: .ok, name: "spaceman", detail: "socket reachable")
        case (.none, .some), (.some, .none):
            return Check(status: .fail, name: "spaceman", detail: "protocol mismatch")
        case (.none, .none):
            return Check(status: .fail, name: "spaceman", detail: "spaceman not running")
        }
    }

    // MARK: - gaps.top

    /// SPEC §3 decision 11: spaceman `[settings.gaps] top` must be >= bar height or windows
    /// cover the bar; bar height + 4 is the suggested value.
    static func checkGapsTop(config: Config?) -> Check {
        let fallbackHeight = Config().bar.height
        let candidate = config?.bar.height ?? fallbackHeight
        // Config validation already bounds this; guard anyway so Int(_:) can never trap.
        let height = candidate.isFinite && candidate > 0 && candidate < 100_000 ? candidate : fallbackHeight
        let expected = Int(height.rounded(.up))
        let path = RebarPaths.spacemanConfigURL.path
        let expectedNote = "needs >= \(expected) (bar height) or windows cover the bar; suggested \(expected + 4)"

        let source: String
        do {
            source = try String(contentsOf: RebarPaths.spacemanConfigURL, encoding: .utf8)
        } catch {
            return Check(status: .warn, name: "gaps.top", detail: "cannot read \(path); \(expectedNote)")
        }

        let root: TOMLValue
        do {
            root = try TOMLParser.parse(source)
        } catch let parseError {
            return Check(
                status: .warn,
                name: "gaps.top",
                detail: "cannot parse \(path): \(parseError.description); \(expectedNote)"
            )
        }

        guard let value = root["settings"]?["gaps"]?["top"] else {
            return Check(status: .warn, name: "gaps.top", detail: "missing in \(path); \(expectedNote)")
        }

        let actual: Double
        switch value.kind {
        case .integer(let number):
            actual = Double(number)
        case .float(let number):
            actual = number
        default:
            return Check(status: .warn, name: "gaps.top", detail: "not a number in \(path); \(expectedNote)")
        }

        guard actual >= Double(expected) else {
            let shown = CLIConstants.fixed(actual)
            return Check(
                status: .warn,
                name: "gaps.top",
                detail: "\(shown) in \(path); \(expectedNote)"
            )
        }
        return Check(
            status: .ok,
            name: "gaps.top",
            detail: "\(CLIConstants.compact(actual)) >= \(expected) in \(path)"
        )
    }

    // MARK: - Menu bar auto-hide

    static func checkMenuBarAutoHide() -> Check {
        // `UserDefaults(suiteName: "NSGlobalDomain")` logs "does not make sense and will not work"
        // on macOS 15, so read the global domain's persistent values directly instead.
        let globalValue = UserDefaults.standard.persistentDomain(forName: "NSGlobalDomain")?["_HIHideMenuBar"] as? Bool
        let hidden = globalValue ?? UserDefaults.standard.bool(forKey: "_HIHideMenuBar")
        if hidden {
            return Check(status: .ok, name: "menu bar auto-hide", detail: "on")
        }
        return Check(
            status: .warn,
            name: "menu bar auto-hide",
            detail: "off (System Settings > Control Center > Automatically hide and show the menu bar > Always)"
        )
    }

    // MARK: - Focus source

    /// Decision 41: the in-process Focus source reads `~/Library/DoNotDisturb/DB`, which
    /// is TCC-protected; `DNDStateService` XPC is rejected without a private entitlement.
    /// The module is off by default, so this is a warning/explanation, not a failure.
    static func checkFocus() -> Check {
        let directory = RebarPaths.focusDBDirectoryURL
        let fd = open(directory.path, O_RDONLY)
        if fd >= 0 {
            close(fd)
            return Check(
                status: .ok,
                name: "focus",
                detail: "Focus database readable; enable it with [modules.focus] enabled = true (off by default)"
            )
        }
        let code = errno
        if code == ENOENT {
            return Check(
                status: .info,
                name: "focus",
                detail: "Focus database not found at ~/Library/DoNotDisturb/DB; [modules.focus] is off by default"
            )
        }
        if code == EACCES || code == EPERM {
            return Check(
                status: .warn,
                name: "focus",
                detail: "Full Disk Access needed for the focus module (System Settings > Privacy & Security > Full Disk Access); [modules.focus] is off by default"
            )
        }
        return Check(
            status: .warn,
            name: "focus",
            detail: "cannot read ~/Library/DoNotDisturb/DB (\(String(cString: strerror(code)))); [modules.focus] is off by default"
        )
    }

    // MARK: - Memory

    static func checkMemory() -> Check {
        guard let pid = BarProcess.runningPID() else {
            return Check(status: .info, name: "memory", detail: "bar not running")
        }
        guard let sample = BarProcess.sample(pid) else {
            return Check(status: .fail, name: "memory", detail: "cannot sample pid \(pid)")
        }
        let megabytes = sample.memoryMB
        let amount = CLIConstants.fixed(megabytes)
        if megabytes > CLIConstants.memoryBudgetMB {
            return Check(
                status: .fail,
                name: "memory",
                detail: "\(amount) MB > 20 MB budget (pid \(pid))"
            )
        }
        return Check(
            status: .ok,
            name: "memory",
            detail: "\(amount) MB (budget 20 MB, pid \(pid))"
        )
    }
}
