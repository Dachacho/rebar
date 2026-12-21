import Darwin
import Foundation

/// `rebar bench [--spawns] [seconds]`: sample phys_footprint + CPU% of the running bar
/// (SPEC §8, §10, §14.13). CPU avg is (CPU delta ÷ wall delta) over the whole window;
/// per-second samples are only used for the max.
enum BenchCommand {
    struct Statistics: Sendable, Equatable {
        var min: Double
        var avg: Double
        var max: Double
    }

    struct Summary: Sendable, Equatable {
        var memoryMB: Statistics
        var cpuAvgPercent: Double
        var cpuMaxPercent: Double
        var cpuTimeSeconds: Double
        var wallTimeSeconds: Double
        var childSpawns: Int
        var checksSpawns: Bool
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
            if cpuAvgPercent > CLIConstants.cpuBudgetPercent {
                let avg = CLIConstants.fixed(cpuAvgPercent)
                messages.append("cpu avg \(avg)% > 0.1% budget")
            }
            if checksSpawns && childSpawns > 0 {
                messages.append("child spawns \(childSpawns) > 0 budget")
            }
            return messages
        }

        var withinBudget: Bool { violations.isEmpty }
    }

    static func run(_ arguments: [String]) -> Int32 {
        if arguments.first == "--settings" {
            return SettingsBenchCommand.run(Array(arguments.dropFirst()))
        }
        var checksSpawns = false
        var seconds: Int?
        for argument in arguments {
            if argument == "--spawns" {
                guard !checksSpawns else {
                    return CLIUsage.error("--spawns given twice")
                }
                checksSpawns = true
            } else if let value = Int(argument), seconds == nil, value >= 1 {
                seconds = value
            } else if Int(argument) != nil {
                if seconds != nil {
                    return CLIUsage.error("bench takes at most one duration")
                }
                return CLIUsage.error("invalid bench duration '\(argument)' (expected a positive integer)")
            } else {
                return CLIUsage.error("unknown bench option '\(argument)'")
            }
        }
        let duration = seconds ?? CLIConstants.benchDefaultSeconds
        guard let pid = BarProcess.runningPID() else {
            CLIOutput.err("bar not running")
            return 1
        }
        return measure(pid: pid, seconds: duration, checksSpawns: checksSpawns)
    }

    static func measure(pid: pid_t, seconds: Int, checksSpawns: Bool = false) -> Int32 {
        guard let baseline = BarProcess.sample(pid) else {
            CLIOutput.err("cannot sample rebar at pid \(pid)")
            return 1
        }
        var footprintSamples: [Double] = [baseline.memoryMB]
        var cpuSamples: [Double] = []
        footprintSamples.reserveCapacity(seconds + 1)
        cpuSamples.reserveCapacity(seconds)
        var observedChildren = BarProcess.childPIDs(of: pid)
        var childActivitySeen = false
        var previous = baseline
        for _ in 0..<seconds {
            Thread.sleep(forTimeInterval: 1.0)
            guard let current = BarProcess.sample(pid) else {
                CLIOutput.err("rebar exited during bench (pid \(pid))")
                return 1
            }
            cpuSamples.append(BarProcess.cpuPercent(previous: previous, current: current))
            if BarProcess.childActivity(previous: previous, current: current) { childActivitySeen = true }
            observedChildren.formUnion(BarProcess.childPIDs(of: pid))
            footprintSamples.append(current.memoryMB)
            previous = current
        }
        // Whole-window CPU: total CPU delta divided by wall-clock delta.
        let final = previous
        let cpuAvg = BarProcess.cpuPercent(previous: baseline, current: final)
        let cpuDelta = final.cpuTimeNanoseconds >= baseline.cpuTimeNanoseconds
            ? final.cpuTimeNanoseconds - baseline.cpuTimeNanoseconds : 0
        let wallDelta = final.wallTimeNanoseconds >= baseline.wallTimeNanoseconds
            ? final.wallTimeNanoseconds - baseline.wallTimeNanoseconds : 0
        var childSpawns = observedChildren.count
        if childActivitySeen && observedChildren.isEmpty { childSpawns = 1 }
        let summary = Summary(
            memoryMB: statistics(footprintSamples),
            cpuAvgPercent: cpuAvg,
            cpuMaxPercent: cpuSamples.max() ?? 0,
            cpuTimeSeconds: Double(cpuDelta) / 1_000_000_000.0,
            wallTimeSeconds: Double(wallDelta) / 1_000_000_000.0,
            childSpawns: childSpawns,
            checksSpawns: checksSpawns,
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
            "cpu:    avg \(CLIConstants.fixed(summary.cpuAvgPercent))% over "
                + "\(CLIConstants.fixed(summary.wallTimeSeconds)) s wall "
                + "(\(CLIConstants.fixed(summary.cpuTimeSeconds, decimals: 3)) s CPU, proc_pid_rusage)  "
                + "max \(CLIConstants.fixed(summary.cpuMaxPercent))% (1 s samples)  (budget 0.1%)"
        )
        if summary.checksSpawns {
            CLIOutput.out(
                "spawns: \(summary.childSpawns) child process(es) over \(summary.seconds) s (budget 0)"
            )
        }
        let violations = summary.violations
        if violations.isEmpty {
            CLIOutput.out("result: ok (within budget)")
        } else {
            CLIOutput.out("result: OVER BUDGET - " + violations.joined(separator: "; "))
        }
    }
}
