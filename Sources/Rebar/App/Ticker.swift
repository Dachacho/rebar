import Foundation

/// One shared timer for the whole bar (SPEC §4). It is adaptive: handlers do any due work
/// and return how many seconds until they next need a tick, and the timer is re-armed for
/// the nearest deadline. That keeps idle wakeups to the slowest duty (CPU/RAM/safety poll)
/// instead of waking the app every second. Generous leeway lets the CPU stay asleep.
@MainActor
final class Ticker {
    private let leeway: DispatchTimeInterval
    private var timer: DispatchSourceTimer?
    private var handlers: [@MainActor () -> TimeInterval] = []
    private var running = false

    init(leeway: TimeInterval = 0.2) {
        self.leeway = .milliseconds(Int((leeway * 1000).rounded()))
    }

    var isRunning: Bool { running }

    func addHandler(_ handler: @escaping @MainActor () -> TimeInterval) {
        handlers.append(handler)
    }

    /// Creates and resumes the timer. Idempotent while already running.
    func start() {
        guard !running else { return }
        running = true
        schedule(after: 0.5)
    }

    /// Cancels the timer. Idempotent; `start()` may be called again later.
    func stop() {
        running = false
        cancelTimer()
    }

    /// Brings the next tick forward (e.g. a source changed state and a duty is now due).
    func wake() {
        guard running else { return }
        schedule(after: 0.05)
    }

    private func schedule(after seconds: TimeInterval) {
        cancelTimer()
        guard running else { return }
        let clamped = min(max(seconds, 0.05), 3600)
        let effectiveLeeway: DispatchTimeInterval = clamped < 1 ? .milliseconds(20) : leeway
        let source = DispatchSource.makeTimerSource(flags: [], queue: .main)
        let deadline = DispatchTime.now() + .microseconds(Int(clamped * 1_000_000))
        source.schedule(deadline: deadline, repeating: .never, leeway: effectiveLeeway)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.fire()
            }
        }
        timer = source
        source.resume()
    }

    private func cancelTimer() {
        guard let source = timer else { return }
        timer = nil
        source.setEventHandler {}
        source.cancel()
    }

    private func fire() {
        guard running else { return }
        timer = nil
        var next = 3600.0
        for handler in handlers {
            next = min(next, handler())
        }
        schedule(after: next)
    }
}
