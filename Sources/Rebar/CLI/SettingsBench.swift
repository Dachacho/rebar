import Foundation

/// `rebar bench --settings [seconds]`: asks the bar to open the settings window, which
/// runs in its own process (SPEC decision 56), then checks that
/// - the settings process stays ≤ 40 MB while open,
/// - the bar's own memory doesn't grow: after closing it must be within 0.5 MB of where it
///   started (the §10 growth budget), not merely under 20 MB.
enum SettingsBenchCommand {
    static let openBudgetMB = 40.0
    static let retainedBudgetMB = 0.5
    static let defaultSeconds = 10

    static func run(_ arguments: [String]) -> Int32 {
        guard arguments.count <= 1 else {
            return CLIUsage.error("bench --settings takes at most one argument: seconds")
        }
        var seconds = defaultSeconds
        if let raw = arguments.first {
            guard let value = Int(raw), value >= 1 else {
                return CLIUsage.error("invalid bench duration '\(raw)' (expected a positive integer)")
            }
            seconds = value
        }
        guard let barPID = BarProcess.runningPID(), let before = BarProcess.sample(barPID)?.memoryMB else {
            CLIOutput.err("bar not running")
            return 1
        }
        if case .failure(let error) = ControlSocketClient.send(.settings) {
            CLIOutput.err("cannot open settings: \(error.message)")
            return 1
        }
        guard let settingsPID = waitForSettingsProcess(timeout: 5) else {
            CLIOutput.err("settings process did not start within 5 s")
            return 1
        }
        Thread.sleep(forTimeInterval: 0.5) // let the window finish building

        var settingsSamples: [Double] = []
        var barSamples: [Double] = []
        for _ in 0...seconds {
            if let sample = BarProcess.sample(settingsPID) { settingsSamples.append(sample.memoryMB) }
            if let sample = BarProcess.sample(barPID) { barSamples.append(sample.memoryMB) }
            Thread.sleep(forTimeInterval: 1.0)
        }

        if case .failure(let error) = ControlSocketClient.send(.settingsClose) {
            CLIOutput.err("cannot close settings: \(error.message)")
            return 1
        }
        let exited = waitForExit(settingsPID, timeout: 5)
        Thread.sleep(forTimeInterval: 1.0)
        guard let after = BarProcess.sample(barPID)?.memoryMB, !settingsSamples.isEmpty, !barSamples.isEmpty else {
            CLIOutput.err("rebar exited during bench (pid \(barPID))")
            return 1
        }

        let settings = BenchCommand.statistics(settingsSamples)
        let bar = BenchCommand.statistics(barSamples)
        var violations: [String] = []
        if settings.max > openBudgetMB {
            violations.append("settings process max \(CLIConstants.fixed(settings.max)) MB > \(Int(openBudgetMB)) MB")
        }
        if after - before > retainedBudgetMB {
            violations.append("bar kept +\(CLIConstants.fixed(after - before)) MB after closing settings")
        }
        if !exited { violations.append("settings process did not exit after closing") }

        CLIOutput.out("bench --settings: bar pid \(barPID), settings pid \(settingsPID), \(seconds) s open")
        CLIOutput.out("settings process: max \(CLIConstants.fixed(settings.max)) MB  (budget \(Int(openBudgetMB)) MB)")
        CLIOutput.out("bar while open:   max \(CLIConstants.fixed(bar.max)) MB")
        CLIOutput.out(
            "bar retained:     \(CLIConstants.fixed(after)) MB after vs \(CLIConstants.fixed(before)) MB before "
                + "(\(after >= before ? "+" : "")\(CLIConstants.fixed(after - before)) MB, budget +\(retainedBudgetMB) MB)"
        )
        CLIOutput.out(violations.isEmpty ? "result: ok (within budget)" : "result: OVER BUDGET - " + violations.joined(separator: "; "))
        return violations.isEmpty ? 0 : 1
    }

    private static func waitForSettingsProcess(timeout: Double) -> pid_t? {
        for _ in 0..<Int(timeout / 0.1) {
            if let pid = SettingsProcess.runningPID() { return pid }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return nil
    }

    private static func waitForExit(_ pid: pid_t, timeout: Double) -> Bool {
        for _ in 0..<Int(timeout / 0.1) {
            if !BarProcess.isAlive(pid) { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }
}
