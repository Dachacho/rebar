import Darwin
import Foundation

/// `rebar bench [seconds]`: sample phys_footprint + CPU% of the running bar (SPEC §8, §10).
enum BenchCommand {
    struct Statistics: Sendable, Equatable {
        var min: Double
        var avg: Double
        var max: Double
    }

    struct Summary: Sendable, Equatable {
        var memoryMB: Statistics
        var cpuPercent: Statistics
        var seconds: Int
        var memorySamples: Int
        var cpuSamples: Int

        /// Budget violations, empty when within budget.
        var violations: [String] {
            var messages: [String] = []
            if memoryMB.avg > CLIConstants.memoryBudgetMB {
                let avg = CLIConstants.fixed(memoryMB.avg)
                messages.append("memory avg \(avg) MB > 20 MB budget")
            }
            if cpuPercent.avg > CLIConstants.cpuBudgetPercent {
                let avg = CLIConstants.fixed(cpuPercent.avg)
                messages.append("cpu avg \(avg)% > 0.1% budget")
            }
            return messages
        }

        var withinBudget: Bool { violations.isEmpty }
    }

    static func run(_ arguments: [String]) -> Int32 {
        guard arguments.count <= 1 else {
            return CLIUsage.error("bench takes at most one argument: seconds")
        }
        let seconds: Int
        if let raw = arguments.first {
            guard let value = Int(raw), value >= 1 else {
                return CLIUsage.error("invalid bench duration '\(raw)' (expected a positive integer)")
            }
            seconds = value
        } else {
            seconds = CLIConstants.benchDefaultSeconds
        }
        guard let pid = BarProcess.runningPID() else {
            CLIOutput.err("bar not running")
            return 1
        }
        return measure(pid: pid, seconds: seconds)
    }

    static func measure(pid: pid_t, seconds: Int) -> Int32 {
        guard let baseline = BarProcess.sample(pid) else {
            CLIOutput.err("cannot sample rebar at pid \(pid)")
            return 1
        }
        var footprintSamples: [Double] = [baseline.memoryMB]
        var cpuSamples: [Double] = []
        footprintSamples.reserveCapacity(seconds + 1)
        cpuSamples.reserveCapacity(seconds)
        var previous = baseline
        for _ in 0..<seconds {
            Thread.sleep(forTimeInterval: 1.0)
            guard let current = BarProcess.sample(pid) else {
                CLIOutput.err("rebar exited during bench (pid \(pid))")
                return 1
            }
            cpuSamples.append(BarProcess.cpuPercent(previous: previous, current: current))
            footprintSamples.append(current.memoryMB)
            previous = current
        }
        let summary = Summary(
            memoryMB: statistics(footprintSamples),
            cpuPercent: statistics(cpuSamples),
            seconds: seconds,
            memorySamples: footprintSamples.count,
            cpuSamples: cpuSamples.count
        )
        report(summary, pid: pid)
        return summary.withinBudget ? 0 : 1
    }

    static func statistics(_ values: [Double]) -> Statistics {
        guard let first = values.first else { return Statistics(min: 0, avg: 0, max: 0) }
        var minimum = first
        var maximum = first
        var total = 0.0
        for value in values {
            minimum = min(minimum, value)
            maximum = max(maximum, value)
            total += value
        }
        return Statistics(min: minimum, avg: total / Double(values.count), max: maximum)
    }

    static func report(_ summary: Summary, pid: pid_t) {
        let memory = summary.memoryMB
        let cpu = summary.cpuPercent
        CLIOutput.out(
            "bench: rebar pid \(pid), \(summary.seconds) s "
                + "(\(summary.memorySamples) memory samples, \(summary.cpuSamples) cpu samples)"
        )
        CLIOutput.out(
            "memory: min \(CLIConstants.fixed(memory.min)) MB  "
                + "avg \(CLIConstants.fixed(memory.avg)) MB  "
                + "max \(CLIConstants.fixed(memory.max)) MB  (budget 20 MB)"
        )
        CLIOutput.out(
            "cpu:    min \(CLIConstants.fixed(cpu.min))%  "
                + "avg \(CLIConstants.fixed(cpu.avg))%  "
                + "max \(CLIConstants.fixed(cpu.max))%  (budget 0.1%)"
        )
        let violations = summary.violations
        if violations.isEmpty {
            CLIOutput.out("result: ok (within budget)")
        } else {
            CLIOutput.out("result: OVER BUDGET - " + violations.joined(separator: "; "))
        }
    }
}
