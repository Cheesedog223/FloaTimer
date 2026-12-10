import Foundation

/// A monotonic clock that keeps advancing while the Mac sleeps.
/// Injected into `TimerEngine` so tests can control time without sleeping.
protocol TimerClock: Sendable {
    /// Seconds since an arbitrary fixed reference point.
    func now() -> TimeInterval
}

/// Production clock. Backed by `ContinuousClock`, which (unlike `SuspendingClock`
/// or `mach_absolute_time`) continues to advance across system sleep, so a stopwatch
/// left running with the lid closed reports true wall-clock elapsed time.
struct SystemClock: TimerClock {
    private static let reference = ContinuousClock.now

    func now() -> TimeInterval {
        let duration = Self.reference.duration(to: ContinuousClock.now)
        let (seconds, attoseconds) = duration.components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}

/// Manually advanced clock for tests.
final class FakeClock: TimerClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: TimeInterval

    init(now: TimeInterval = 0) {
        current = now
    }

    func now() -> TimeInterval {
        lock.withLock { current }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { current += seconds }
    }
}
