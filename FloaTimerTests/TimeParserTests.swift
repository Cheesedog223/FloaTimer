import XCTest
@testable import FloaTimer

final class TimeParserTests: XCTestCase {
    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .current
        return cal
    }()

    /// 2026-08-19 10:00:00 UTC
    private var tenAM: Date {
        DateComponents(calendar: calendar, year: 2026, month: 8, day: 19, hour: 10).date ?? Date()
    }

    private func parse(_ text: String, now: Date? = nil) -> TimeInterval? {
        TimeParser.parse(text, now: now ?? tenAM, calendar: calendar)
    }

    // MARK: Spec table

    func testBareNumberIsMinutes() {
        XCTAssertEqual(parse("25"), 25 * 60)
    }

    func testMinuteVariants() {
        XCTAssertEqual(parse("25m"), 25 * 60)
        XCTAssertEqual(parse("25 min"), 25 * 60)
        XCTAssertEqual(parse("25 minutes"), 25 * 60)
    }

    func testSeconds() {
        XCTAssertEqual(parse("90s"), 90)
    }

    func testHourMinuteVariants() {
        XCTAssertEqual(parse("1h30"), 90 * 60)
        XCTAssertEqual(parse("1h30m"), 90 * 60)
        XCTAssertEqual(parse("1:30:00"), 90 * 60)
    }

    func testColonMinutesSeconds() {
        XCTAssertEqual(parse("5:00"), 5 * 60)
        XCTAssertEqual(parse("0:30"), 30)
        XCTAssertEqual(parse("90:00"), 90 * 60)
    }

    func testCompoundUnits() {
        XCTAssertEqual(parse("2h 15m 30s"), 2 * 3600 + 15 * 60 + 30)
        XCTAssertEqual(parse("2h15m30s"), 2 * 3600 + 15 * 60 + 30)
        XCTAssertEqual(parse("5m30"), 5 * 60 + 30)
    }

    func testClockTimeLaterToday() {
        // 10:00 → 17:00 is seven hours away.
        XCTAssertEqual(parse("5pm"), 7 * 3600)
        XCTAssertEqual(parse("17:00"), 7 * 3600)
        XCTAssertEqual(parse("5:30 PM"), 7 * 3600 + 30 * 60)
        XCTAssertEqual(parse("12pm"), 2 * 3600)
    }

    func testClockTimeAlreadyPassedRollsToTomorrow() {
        // 10:00 → 9am is 23 hours away.
        XCTAssertEqual(parse("9am"), 23 * 3600)
        XCTAssertEqual(parse("10am"), 24 * 3600)   // exactly now → tomorrow
        XCTAssertEqual(parse("12am"), 14 * 3600)
    }

    // MARK: Forgiveness

    func testWhitespaceAndCase() {
        XCTAssertEqual(parse("  25 M  "), 25 * 60)
        XCTAssertEqual(parse("1H 30MIN"), 90 * 60)
    }

    func testFractionalValues() {
        XCTAssertEqual(parse("1.5h"), 90 * 60)
        XCTAssertEqual(parse("0.5"), 30)
    }

    // MARK: Malformed input → nil, never crash

    func testMalformed() {
        let bad = ["", "   ", "abc", "25x", "1h1h", "30m 1h", "5m 5m", "1:2:3:4", "5:60",
                   "-5", "0", "0m", "0:00", "25pm", ":", "h", "1h ago", "13pm", "5:00pm:00"]
        for input in bad {
            XCTAssertNil(parse(input), "expected nil for \(input.debugDescription)")
        }
    }
}
