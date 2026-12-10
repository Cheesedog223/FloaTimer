import AppKit
import Combine
import Foundation

/// One timer window's state: a stopwatch or a countdown. Wraps a `TimerEngine`
/// (using only the half that matches its kind), drives redraws with a run-loop
/// timer, and holds the App Nap / sleep-prevention activity while running.
@MainActor
final class TimerModel: ObservableObject, Identifiable {
    let id: UUID
    let engine: TimerEngine
    private weak var app: AppModel?

    @Published var config: TimerConfig {
        didSet { if config != oldValue { app?.saveTimers() } }
    }
    @Published private(set) var isFlashing = false
    /// End of the 3-2-1 delayed start, while one is pending.
    @Published private(set) var pendingStartEnd: Date?
    /// True while the title is being edited inline.
    @Published var isRenaming = false
    @Published var showingSettings = false  // gear popover on the window
    /// Bumped on every display tick purely to invalidate SwiftUI views.
    @Published private(set) var tick = 0

    /// Text in the countdown entry field, and whether the last submit failed to parse.
    @Published var countdownInput = ""
    @Published private(set) var countdownInputInvalid = false

    private var ticker: Timer?
    private var tickerInterval: TimeInterval = 0
    private var pendingStartTimer: Timer?
    private var lastDelayTickSecond = 0
    private var flashTask: Task<Void, Never>?
    private var activity: NSObjectProtocol?
    private var subscriptions: Set<AnyCancellable> = []

    init(config: TimerConfig, app: AppModel, engine: TimerEngine = TimerEngine()) {
        id = config.id
        self.config = config
        self.app = app
        self.engine = engine
        engine.setCountdown(duration: config.countdownTarget)
        countdownInput = TimeFormatter.string(from: config.countdownTarget)
        engine.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &subscriptions)
        engine.onCountdownFinished = { [weak self] in self?.countdownDidFinish() }
    }

    var kind: TimerKind { config.kind }
    private var settings: AppSettings { app?.settings ?? AppSettings() }

    // MARK: State

    var state: RunState {
        kind == .stopwatch ? engine.stopwatchState : engine.countdownState
    }

    var isRunning: Bool { state == .running }

    /// Elapsed for a stopwatch; remaining (negative in overtime) for a countdown.
    var displayTime: TimeInterval {
        kind == .stopwatch ? engine.stopwatchElapsed : engine.countdownRemaining
    }

    var isOvertime: Bool { kind == .countdown && engine.isCountdownOvertime }

    // MARK: Actions

    func toggle() { isRunning || pendingStartEnd != nil ? pause() : start() }

    /// Starts (with the optional 3-2-1 delay when starting from zero) or resumes.
    func start() {
        app?.noteUsed(self)
        guard !isRunning, pendingStartEnd == nil else { return }
        if state == .idle && settings.startDelay > 0 {
            beginDelayedStart(seconds: settings.startDelay)
        } else {
            startNow()
        }
    }

    func pause() {
        cancelPendingStart()
        kind == .stopwatch ? engine.pauseStopwatch() : engine.pauseCountdown()
        restartTickerIfNeeded()
    }

    func reset() {
        app?.noteUsed(self)
        cancelPendingStart()
        if kind == .countdown {
            if engine.countdownHasFinished { app?.alert.stop() }
            stopFlashing()
            engine.resetCountdown()
        } else {
            engine.resetStopwatch()
        }
        restartTickerIfNeeded()
    }

    func lap() {
        app?.noteUsed(self)
        engine.lap()
    }

    func adjustCountdown(by delta: TimeInterval) {
        app?.noteUsed(self)
        let wasFinished = engine.countdownHasFinished
        engine.adjustCountdown(by: delta)
        if wasFinished && !engine.countdownHasFinished {
            app?.alert.stop()
            stopFlashing()
        }
    }

    /// Menu preset: sets a new countdown length and starts it.
    func setCountdownAndStart(_ seconds: TimeInterval) {
        applyCountdownTarget(seconds)
        start()
    }

    /// Parses `countdownInput`; on failure keeps the previous length and flags the field.
    func submitCountdownInput() {
        guard let seconds = TimeParser.parse(countdownInput) else {
            countdownInputInvalid = true
            return
        }
        applyCountdownTarget(seconds)
        restartTickerIfNeeded()
    }

    func clearCountdownInputError() { countdownInputInvalid = false }

    private func applyCountdownTarget(_ seconds: TimeInterval) {
        cancelPendingStart()
        if engine.countdownHasFinished { app?.alert.stop() }
        stopFlashing()
        countdownInputInvalid = false
        engine.setCountdown(duration: seconds)
        countdownInput = TimeFormatter.string(from: seconds)
        config.countdownTarget = seconds
    }

    func rename(to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { config.name = String(trimmed.prefix(40)) }
        isRenaming = false
    }

    func stopFlashing() {
        flashTask?.cancel()
        isFlashing = false
    }

    /// Stops timers and releases the power assertion before the window goes away.
    func prepareForRemoval() {
        cancelPendingStart()
        ticker?.invalidate()
        ticker = nil
        if engine.countdownHasFinished { app?.alert.stop() }
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    func settingsDidChange() { restartTickerIfNeeded(force: true) }

    private func startNow() {
        kind == .stopwatch ? engine.startStopwatch() : engine.startCountdown()
        restartTickerIfNeeded()
    }

    // MARK: Delayed (3-2-1) start

    var delayRemaining: Int? {
        pendingStartEnd.map { max(1, Int(ceil($0.timeIntervalSinceNow))) }
    }

    private func beginDelayedStart(seconds delay: Int) {
        pendingStartEnd = Date().addingTimeInterval(TimeInterval(delay))
        lastDelayTickSecond = delay
        playDelayTick()
        // A one-shot timer fires the start on time; the ticker only redraws the digit.
        let timer = Timer(timeInterval: TimeInterval(delay), repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.cancelPendingStart()
                self?.startNow()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pendingStartTimer = timer
        restartTickerIfNeeded()
    }

    private func cancelPendingStart() {
        guard pendingStartEnd != nil else { return }
        pendingStartTimer?.invalidate()
        pendingStartTimer = nil
        pendingStartEnd = nil
        restartTickerIfNeeded()
    }

    private func playDelayTick() {
        guard settings.tickDuringDelay else { return }
        NSSound(named: "Tink")?.play()
    }

    // MARK: Ticker

    private func restartTickerIfNeeded(force: Bool = false) {
        var interval: TimeInterval = 0
        if pendingStartEnd != nil {
            interval = 0.1
        } else if engine.isAnythingRunning {
            interval = settings.precision.refreshRate
        }
        if interval != tickerInterval || force {
            ticker?.invalidate()
            ticker = nil
            tickerInterval = interval
            if interval > 0 {
                let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.onTick() }
                }
                // .common mode: the default mode is starved during window drags and
                // menu tracking, which would freeze the readout.
                RunLoop.main.add(timer, forMode: .common)
                ticker = timer
            }
        }
        updateActivity()
    }

    private func onTick() {
        tick &+= 1
        engine.poll()
        if let remaining = delayRemaining, remaining < lastDelayTickSecond {
            lastDelayTickSecond = remaining
            playDelayTick()
        }
    }

    // MARK: App Nap / sleep

    private func updateActivity() {
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
        guard engine.isAnythingRunning || pendingStartEnd != nil else { return }
        var options: ProcessInfo.ActivityOptions = [.userInitiated]
        if settings.keepAwakeWhileRunning { options.insert(.idleSystemSleepDisabled) }
        activity = ProcessInfo.processInfo.beginActivity(options: options, reason: "FloaTimer running")
    }

    // MARK: Completion

    private func countdownDidFinish() {
        app?.alert.play(settings.alertSound, repeat: settings.soundRepeat)
        guard settings.flashOnFinish else { return }
        isFlashing = true
        flashTask?.cancel()
        flashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            self?.isFlashing = false
        }
    }
}
