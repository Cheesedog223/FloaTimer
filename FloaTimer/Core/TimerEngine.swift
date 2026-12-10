import Foundation
import Combine

enum RunState: Equatable, Sendable {
    case idle
    case running
    case paused
}

struct Lap: Identifiable, Equatable, Sendable {
    /// 1-based lap number.
    let id: Int
    /// Stopwatch reading when the lap was taken.
    let split: TimeInterval
    /// Time since the previous lap (or since start for lap 1).
    let duration: TimeInterval
}

/// A start/pause/resume-able span of time. Stores the instant it was last
/// started plus everything accumulated before that; never accumulates ticks.
struct RunningInterval: Equatable, Sendable {
    private(set) var accumulated: TimeInterval = 0
    private(set) var startedAt: TimeInterval?

    var isRunning: Bool { startedAt != nil }

    var state: RunState {
        if isRunning { return .running }
        return accumulated == 0 ? .idle : .paused
    }

    func elapsed(at now: TimeInterval) -> TimeInterval {
        accumulated + (startedAt.map { now - $0 } ?? 0)
    }

    mutating func start(at now: TimeInterval) {
        guard startedAt == nil else { return }
        startedAt = now
    }

    mutating func pause(at now: TimeInterval) {
        guard let startedAt else { return }
        accumulated += now - startedAt
        self.startedAt = nil
    }

    mutating func reset() {
        self = RunningInterval()
    }
}

/// Owns all stopwatch and countdown state. Pure logic — no timers, no AppKit.
/// The UI drives redraws with its own ticker and calls `poll()` on each tick
/// so countdown completion is derived from the clock, not from a scheduled timer.
///
/// `ObservableObject` rather than `@Observable` because the deployment target is
/// macOS 13 and Observation requires macOS 14.
@MainActor
final class TimerEngine: ObservableObject {
    private let clock: any TimerClock

    // MARK: Stopwatch

    @Published private(set) var stopwatch = RunningInterval()
    @Published private(set) var laps: [Lap] = []

    // MARK: Countdown

    /// Length of the countdown. Adjusted on the fly by `adjustCountdown(by:)`.
    @Published private(set) var countdownDuration: TimeInterval = 5 * 60
    @Published private(set) var countdown = RunningInterval()
    /// Set once the countdown crosses zero; cleared by reset or by adding time back.
    @Published private(set) var countdownHasFinished = false

    /// Called exactly once when the countdown reaches zero (from `poll()`).
    var onCountdownFinished: (() -> Void)?

    init(clock: any TimerClock = SystemClock()) {
        self.clock = clock
    }

    private var now: TimeInterval { clock.now() }

    // MARK: - Stopwatch API

    var stopwatchState: RunState { stopwatch.state }
    var stopwatchElapsed: TimeInterval { stopwatch.elapsed(at: now) }

    func startStopwatch() { stopwatch.start(at: now) }
    func pauseStopwatch() { stopwatch.pause(at: now) }

    func toggleStopwatch() {
        stopwatch.isRunning ? pauseStopwatch() : startStopwatch()
    }

    func resetStopwatch() {
        stopwatch.reset()
        laps = []
    }

    /// Records a lap at the current reading. No-op unless the stopwatch has started.
    func lap() {
        guard stopwatch.state != .idle else { return }
        let split = stopwatchElapsed
        let previous = laps.last?.split ?? 0
        laps.append(Lap(id: laps.count + 1, split: split, duration: split - previous))
    }

    /// Plain-text export of all laps, one per line.
    func lapsAsText(precision: Precision = .hundredths) -> String {
        laps.map { lap in
            "Lap \(lap.id)\t\(TimeFormatter.string(from: lap.duration, precision: precision))"
                + "\t\(TimeFormatter.string(from: lap.split, precision: precision))"
        }.joined(separator: "\n")
    }

    // MARK: - Countdown API

    var countdownState: RunState { countdown.state }

    /// Seconds left; negative once in overtime.
    var countdownRemaining: TimeInterval { countdownDuration - countdown.elapsed(at: now) }
    var isCountdownOvertime: Bool { countdownRemaining < 0 }

    /// Sets a new target and resets the countdown to it.
    func setCountdown(duration: TimeInterval) {
        countdownDuration = max(0, duration)
        countdown.reset()
        countdownHasFinished = false
    }

    func startCountdown() {
        guard countdownDuration > 0 || countdown.state != .idle else { return }
        countdown.start(at: now)
    }

    func pauseCountdown() { countdown.pause(at: now) }

    func toggleCountdown() {
        countdown.isRunning ? pauseCountdown() : startCountdown()
    }

    func resetCountdown() {
        countdown.reset()
        countdownHasFinished = false
    }

    /// Adds (or, if negative, subtracts) time from the running or paused countdown.
    /// Subtracting past zero puts it into overtime; adding time back out of overtime
    /// re-arms the completion alert.
    func adjustCountdown(by delta: TimeInterval) {
        countdownDuration = max(0, countdownDuration + delta)
        if countdownHasFinished && countdownRemaining > 0 {
            countdownHasFinished = false
        }
    }

    /// Call from the display tick. Fires `onCountdownFinished` once when the
    /// target instant has passed — including after a sleep/wake that skipped
    /// straight over zero.
    func poll() {
        guard countdown.state != .idle, !countdownHasFinished, countdownRemaining <= 0 else { return }
        countdownHasFinished = true
        onCountdownFinished?()
    }

    // MARK: - Convenience

    var isAnythingRunning: Bool { stopwatch.isRunning || countdown.isRunning }

    func startBoth() {
        startStopwatch()
        startCountdown()
    }

    func pauseBoth() {
        pauseStopwatch()
        pauseCountdown()
    }

    func resetBoth() {
        resetStopwatch()
        resetCountdown()
    }
}
