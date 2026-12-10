import XCTest
@testable import FloaTimer

@MainActor
final class TimerEngineTests: XCTestCase {
    // XCTest instantiates the case afresh for every test method, so these are per-test.
    private let clock = FakeClock(now: 1_000)
    private lazy var engine = TimerEngine(clock: clock)

    // MARK: Stopwatch

    func testStopwatchStartsIdle() {
        XCTAssertEqual(engine.stopwatchState, .idle)
        XCTAssertEqual(engine.stopwatchElapsed, 0)
        clock.advance(by: 10)
        XCTAssertEqual(engine.stopwatchElapsed, 0, "idle stopwatch must not advance")
    }

    func testStopwatchStartPauseResumeReset() {
        engine.startStopwatch()
        XCTAssertEqual(engine.stopwatchState, .running)
        clock.advance(by: 5)
        XCTAssertEqual(engine.stopwatchElapsed, 5, accuracy: 1e-9)

        engine.pauseStopwatch()
        XCTAssertEqual(engine.stopwatchState, .paused)
        clock.advance(by: 100)
        XCTAssertEqual(engine.stopwatchElapsed, 5, accuracy: 1e-9, "paused stopwatch must hold")

        engine.startStopwatch()
        clock.advance(by: 2.5)
        XCTAssertEqual(engine.stopwatchElapsed, 7.5, accuracy: 1e-9)

        engine.resetStopwatch()
        XCTAssertEqual(engine.stopwatchState, .idle)
        XCTAssertEqual(engine.stopwatchElapsed, 0)
    }

    func testStopwatchToggleAndDoubleStartAreSafe() {
        engine.startStopwatch()
        clock.advance(by: 3)
        engine.startStopwatch()  // must not restart the interval
        clock.advance(by: 3)
        XCTAssertEqual(engine.stopwatchElapsed, 6, accuracy: 1e-9)

        engine.toggleStopwatch()
        XCTAssertEqual(engine.stopwatchState, .paused)
        engine.toggleStopwatch()
        XCTAssertEqual(engine.stopwatchState, .running)
    }

    func testStopwatchSurvivesEightHourSleep() {
        engine.startStopwatch()
        clock.advance(by: 60)
        clock.advance(by: 8 * 3600)  // lid closed
        clock.advance(by: 60)
        XCTAssertEqual(engine.stopwatchElapsed, 8 * 3600 + 120, accuracy: 1e-9)
    }

    func testLaps() {
        engine.lap()
        XCTAssertTrue(engine.laps.isEmpty, "no laps while idle")

        engine.startStopwatch()
        clock.advance(by: 10)
        engine.lap()
        clock.advance(by: 15)
        engine.lap()
        engine.pauseStopwatch()
        clock.advance(by: 100)
        engine.lap()  // lap while paused records the frozen reading

        XCTAssertEqual(engine.laps.count, 3)
        XCTAssertEqual(engine.laps[0], Lap(id: 1, split: 10, duration: 10))
        XCTAssertEqual(engine.laps[1], Lap(id: 2, split: 25, duration: 15))
        XCTAssertEqual(engine.laps[2], Lap(id: 3, split: 25, duration: 0))

        XCTAssertEqual(
            engine.lapsAsText(precision: .seconds),
            "Lap 1\t00:10\t00:10\nLap 2\t00:15\t00:25\nLap 3\t00:00\t00:25"
        )

        engine.resetStopwatch()
        XCTAssertTrue(engine.laps.isEmpty)
    }

    // MARK: Countdown

    func testCountdownCountsDown() {
        engine.setCountdown(duration: 60)
        XCTAssertEqual(engine.countdownRemaining, 60)
        XCTAssertEqual(engine.countdownState, .idle)

        engine.startCountdown()
        clock.advance(by: 20)
        XCTAssertEqual(engine.countdownRemaining, 40, accuracy: 1e-9)

        engine.pauseCountdown()
        clock.advance(by: 20)
        XCTAssertEqual(engine.countdownRemaining, 40, accuracy: 1e-9)

        engine.startCountdown()
        clock.advance(by: 10)
        XCTAssertEqual(engine.countdownRemaining, 30, accuracy: 1e-9)

        engine.resetCountdown()
        XCTAssertEqual(engine.countdownRemaining, 60)
        XCTAssertEqual(engine.countdownState, .idle)
    }

    func testCountdownCrossesZeroIntoOvertimeAndFiresOnce() {
        var fired = 0
        engine.onCountdownFinished = { fired += 1 }
        engine.setCountdown(duration: 10)
        engine.startCountdown()

        clock.advance(by: 9)
        engine.poll()
        XCTAssertEqual(fired, 0)
        XCTAssertFalse(engine.isCountdownOvertime)

        clock.advance(by: 1)
        engine.poll()
        XCTAssertEqual(fired, 1, "fires exactly at zero")
        XCTAssertTrue(engine.countdownHasFinished)

        clock.advance(by: 5)
        engine.poll()
        engine.poll()
        XCTAssertEqual(fired, 1, "must not re-fire")
        XCTAssertTrue(engine.isCountdownOvertime)
        XCTAssertEqual(engine.countdownRemaining, -5, accuracy: 1e-9)
        XCTAssertEqual(engine.countdownState, .running, "keeps counting up in overtime")
    }

    func testCountdownFiresAfterSleepThatSkippedZero() {
        var fired = 0
        engine.onCountdownFinished = { fired += 1 }
        engine.setCountdown(duration: 10 * 60)
        engine.startCountdown()

        clock.advance(by: 8 * 3600)  // asleep straight through the target
        engine.poll()
        XCTAssertEqual(fired, 1)
        XCTAssertEqual(engine.countdownRemaining, -(8 * 3600 - 600), accuracy: 1e-9)
    }

    func testCountdownDoesNotFireWhilePausedBeforeZeroOrWhenIdle() {
        var fired = 0
        engine.onCountdownFinished = { fired += 1 }
        engine.setCountdown(duration: 10)
        engine.poll()
        XCTAssertEqual(fired, 0, "idle countdown never fires")

        engine.startCountdown()
        clock.advance(by: 5)
        engine.pauseCountdown()
        clock.advance(by: 100)
        engine.poll()
        XCTAssertEqual(fired, 0, "paused countdown holds at 5s remaining")
        XCTAssertEqual(engine.countdownRemaining, 5, accuracy: 1e-9)
    }

    func testAdjustCountdownOnTheFly() {
        var fired = 0
        engine.onCountdownFinished = { fired += 1 }
        engine.setCountdown(duration: 60)
        engine.startCountdown()
        clock.advance(by: 30)

        engine.adjustCountdown(by: 60)
        XCTAssertEqual(engine.countdownRemaining, 90, accuracy: 1e-9)

        engine.adjustCountdown(by: -100)  // pushes into overtime
        XCTAssertEqual(engine.countdownRemaining, -10, accuracy: 1e-9)
        engine.poll()
        XCTAssertEqual(fired, 1)

        engine.adjustCountdown(by: 60)  // back out of overtime re-arms the alert
        XCTAssertFalse(engine.countdownHasFinished)
        clock.advance(by: 50)
        engine.poll()
        XCTAssertEqual(fired, 2)
    }

    func testAdjustNeverMakesDurationNegative() {
        engine.setCountdown(duration: 30)
        engine.adjustCountdown(by: -100)
        XCTAssertEqual(engine.countdownDuration, 0)
    }

    func testCannotStartZeroLengthCountdown() {
        engine.setCountdown(duration: 0)
        engine.startCountdown()
        XCTAssertEqual(engine.countdownState, .idle)
    }

    // MARK: Both

    func testStartPauseResetBoth() {
        engine.setCountdown(duration: 100)
        engine.startBoth()
        XCTAssertTrue(engine.isAnythingRunning)
        clock.advance(by: 10)
        engine.pauseBoth()
        XCTAssertFalse(engine.isAnythingRunning)
        XCTAssertEqual(engine.stopwatchElapsed, 10, accuracy: 1e-9)
        XCTAssertEqual(engine.countdownRemaining, 90, accuracy: 1e-9)

        engine.resetBoth()
        XCTAssertEqual(engine.stopwatchState, .idle)
        XCTAssertEqual(engine.countdownState, .idle)
        XCTAssertEqual(engine.countdownRemaining, 100)
    }
}
