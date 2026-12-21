import Foundation

/// The shared ticker's duties (SPEC §4): each returns the seconds until it is next due,
/// so the one adaptive timer sleeps until the nearest duty.
@MainActor
extension BarController {
    /// Runs every due duty and returns the seconds until the next one is due.
    func tick() -> TimeInterval {
        let now = Date()
        var next = pollWorkspaceSafety(now: now)
        next = min(next, sampleCpuRamIfDue(now: now))
        next = min(next, refreshClockIfDue(now: now))
        next = min(next, refreshRSSIIfDue(now: now))
        next = min(next, fullscreenMonitor.due(now: now))
        next = min(next, expireBadgesIfDue(now: now))
        next = min(next, popupHost.tick(now: now))
        return next
    }

    func expireBadgesIfDue(now: Date) -> TimeInterval {
        if badges.expireIfDue(now: now) { renderAll() }
        guard let deadline = badges.nextDeadline else { return 3600 }
        return max(0.05, deadline.timeIntervalSince(now))
    }

    func pollWorkspaceSafety(now: Date) -> TimeInterval {
        if now.timeIntervalSince(lastWorkspaceSafetyPoll) >= Self.workspaceSafetyPollInterval {
            lastWorkspaceSafetyPoll = now
            triggerWorkspaceRefresh()
        }
        return max(0.05, lastWorkspaceSafetyPoll.addingTimeInterval(Self.workspaceSafetyPollInterval).timeIntervalSince(now))
    }

    func sampleCpuRamIfDue(now: Date) -> TimeInterval {
        let cpuInterval = store.config.modules.cpu.interval
        let ramInterval = store.config.modules.ram.interval
        let interval = max(0.1, min(cpuInterval, ramInterval))
        if now.timeIntervalSince(lastCpuRamSample) >= interval {
            lastCpuRamSample = now
            let sample = systemSource.sample()
            state.cpuPercent = sample.cpuPercent
            state.ramPercent = sample.ramPercent
            if sample.cpuPercent == nil { lastCpuRamSample = now.addingTimeInterval(1 - interval) }
            renderAll()
        }
        return max(0.05, lastCpuRamSample.addingTimeInterval(interval).timeIntervalSince(now))
    }

    func refreshClockIfDue(now: Date) -> TimeInterval {
        if store.config.modules.clock.format.contains("%S") {
            renderAll()
            return 1
        }
        let minute = Self.epochMinute(for: now)
        if lastClockMinute != minute {
            lastClockMinute = minute
            renderAll()
        }
        let elapsed = now.timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
        return max(0.05, 60 - elapsed)
    }

    static func epochMinute(for date: Date) -> Int { Int(date.timeIntervalSince1970 / 60) }

    func refreshRSSIIfDue(now: Date) -> TimeInterval {
        guard state.network.isConnected else { return 60 }
        if now.timeIntervalSince(lastRSSIRefresh) >= Self.rssiInterval {
            lastRSSIRefresh = now
            netSource.refreshRSSI()
        }
        return max(0.05, lastRSSIRefresh.addingTimeInterval(Self.rssiInterval).timeIntervalSince(now))
    }
}
