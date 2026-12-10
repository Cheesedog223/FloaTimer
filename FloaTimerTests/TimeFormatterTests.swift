import XCTest
@testable import FloaTimer

final class TimeFormatterTests: XCTestCase {
    func testWholeSeconds() {
        XCTAssertEqual(TimeFormatter.string(from: 0, precision: .seconds), "00:00")
        XCTAssertEqual(TimeFormatter.string(from: 5, precision: .seconds), "00:05")
        XCTAssertEqual(TimeFormatter.string(from: 65, precision: .seconds), "01:05")
        XCTAssertEqual(TimeFormatter.string(from: 3599, precision: .seconds), "59:59")
    }

    func testTenthsAndHundredths() {
        XCTAssertEqual(TimeFormatter.string(from: 65.37, precision: .tenths), "01:05.3")
        XCTAssertEqual(TimeFormatter.string(from: 65.37, precision: .hundredths), "01:05.37")
        XCTAssertEqual(TimeFormatter.string(from: 0.05, precision: .hundredths), "00:00.05")
    }

    func testTruncatesRatherThanRounds() {
        XCTAssertEqual(TimeFormatter.string(from: 59.999, precision: .seconds), "00:59")
        XCTAssertEqual(TimeFormatter.string(from: 59.999, precision: .tenths), "00:59.9")
        XCTAssertEqual(TimeFormatter.string(from: 59.999, precision: .hundredths), "00:59.99")
    }

    func testHoursRollover() {
        XCTAssertEqual(TimeFormatter.string(from: 3600, precision: .seconds), "1:00:00")
        XCTAssertEqual(TimeFormatter.string(from: 3661.5, precision: .tenths), "1:01:01.5")
        XCTAssertEqual(TimeFormatter.string(from: 36_000 + 125, precision: .seconds), "10:02:05")
        XCTAssertEqual(TimeFormatter.string(from: 100 * 3600, precision: .seconds), "100:00:00")
    }

    func testNegativeOvertime() {
        XCTAssertEqual(TimeFormatter.string(from: -5.5, precision: .tenths), "-00:05.5")
        XCTAssertEqual(TimeFormatter.string(from: -3600, precision: .seconds), "-1:00:00")
        XCTAssertEqual(TimeFormatter.string(from: -0.4, precision: .seconds), "-00:00")
    }

    func testRefreshRates() {
        XCTAssertEqual(Precision.seconds.refreshRate, 1.0)
        XCTAssertEqual(Precision.tenths.refreshRate, 0.1, accuracy: 1e-9)
        XCTAssertEqual(Precision.hundredths.refreshRate, 1.0 / 30, accuracy: 1e-9)
    }
}
