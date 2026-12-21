import Foundation

/// `rebar bench --settings [seconds]`: opens the settings window through the
/// control socket, checks memory while it is open (≤ 40 MB), closes it, then
/// checks that the bar is back within the §10 budget (≤ 20 MB) within 10 s.
enum SettingsBenchCommand {
    static let openBudgetMB = 40.0
    static let recoveryBudgetMB = CLIConstants.memoryBudgetMB
    static let recoveryLimitSeconds = 10.0
    static let defaultSeconds = 10

    static func run(_ arguments: [String]) -> Int32 {
        guard arguments.count <= 1 else {
            return CLIUsage.error("bench --settings takes at most one argument: seconds")
        }
        let seconds: Int
        if let raw = arguments.first {
            guard let value = Int(raw), value >= 1 else {
                return CLIUsage.error("invalid bench duration '\(raw)' (expected a positive integer)")
            }
            seconds = value
        } else {
            seconds = defaultSeconds
        }
        guard let pid = BarProcess.runningPID() else {
            CLIOutput.err("bar not running")
            return 1
        }
        switch ControlSocketClient.send(.settings) {
        case .success:
            break
        case .failure(let error):
            CLIOutput.err("cannot open settings: \(error.message)")
            return 1
        }
        // Let the window finish building before sampling.
        Thread.sleep(forTimeInterval: 0.5)

        var openSamples: [Double] = []
        guard let first = BarProcess.sample(pid) else {
            CLIOutput.err("cannot sample rebar at pid \(pid)")
            return 1
        }
        openSamples.append(first.memoryMB)
        for _ in 0..<seconds {
            Thread.sleep(forTimeInterval: 1.0)
            guard let sample = BarProcess.sample(pid) else {
                CLIOutput.err("rebar exited during bench (pid \(pid))")
                return 1
            }
            openSamples.append(sample.memoryMB)
        }

        switch ControlSocketClient.send(.settingsClose) {
        case .success:
            break
        case .failure(let error):
            CLIOutput.err("cannot close settings: \(error.message)")
            return 1
        }

        let recovery = measureRecovery(pid: pid, limitSeconds: recoveryLimitSeconds)
        let stats = BenchCommand.statistics(openSamples)
        let violations = violations(openMaxMB: stats.max, recoverySeconds: recovery)
        report(pid: pid, openStats: stats, seconds: seconds, recoverySeconds: recovery, violations: violations)
        return violations.isEmpty ? 0 : 1
    }

    /// Waits until memory is back within the steady-state budget, sampling every 0.25 s.
    static func measureRecovery(pid: pid_t, limitSeconds: Double) -> Double? {
        let limit = max(0, limitSeconds)
        let steps = Int((limit / 0.25).rounded(.up))
        for step in 0...steps {
            if let sample = BarProcess.sample(pid), sample.memoryMB <= recoveryBudgetMB {
                return Double(step) * 0.25
            }
            if step < steps { Thread.sleep(forTimeInterval: 0.25) }
        }
        return nil
    }

    static func violations(openMaxMB: Double, recoverySeconds: Double?) -> [String] {
        var messages: [String] = []
        if openMaxMB > openBudgetMB {
            messages.append("settings memory max \(CLIConstants.fixed(openMaxMB)) MB > 40 MB budget")
        }
        if recoverySeconds == nil {
            messages.append("memory did not return to <= 20 MB within 10 s after closing settings")
        }
        return messages
    }

    static func report(
        pid: pid_t, openStats: BenchCommand.Statistics, seconds: Int,
        recoverySeconds: Double?, violations: [String]
    ) {
        CLIOutput.out("bench --settings: rebar pid \(pid), \(seconds) s while open")
        CLIOutput.out(
            "open memory: min \(CLIConstants.fixed(openStats.min)) MB  "
                + "avg \(CLIConstants.fixed(openStats.avg)) MB  "
                + "max \(CLIConstants.fixed(openStats.max)) MB  (budget 40 MB)"
        )
        if let recoverySeconds {
            CLIOutput.out("recovered to <= 20 MB in \(CLIConstants.fixed(recoverySeconds)) s (limit 10 s)")
        } else {
            CLIOutput.out("recovery: did not reach <= 20 MB within 10 s")
        }
        if violations.isEmpty {
            CLIOutput.out("result: ok (within budget)")
        } else {
            CLIOutput.out("result: OVER BUDGET - " + violations.joined(separator: "; "))
        }
    }
}
