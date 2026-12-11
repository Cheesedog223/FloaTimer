import XCTest
@testable import FloaTimer

final class SettingsTests: XCTestCase {
    private let builtIn = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let external = CGRect(x: 1440, y: 0, width: 2560, height: 1440)

    // MARK: Frame restoration

    func testOnScreenFrameIsKept() {
        let saved = CGRect(x: 2000, y: 500, width: 280, height: 150)
        let frame = FramePlacement.restoredFrame(
            saved: saved, defaultSize: .zero, screens: [builtIn, external], mainScreen: builtIn)
        XCTAssertEqual(frame, saved)
    }

    func testOffScreenFrameFallsBackToMainScreenCentre() {
        // Saved on the external display, which has since been unplugged.
        let saved = CGRect(x: 2000, y: 500, width: 280, height: 150)
        let frame = FramePlacement.restoredFrame(
            saved: saved, defaultSize: .zero, screens: [builtIn], mainScreen: builtIn)
        XCTAssertEqual(frame, CGRect(x: 580, y: 375, width: 280, height: 150))
    }

    func testBarelyVisibleFrameCountsAsOffScreen() {
        // Only a 10pt sliver overlaps the screen: not grabbable, so recentre.
        let saved = CGRect(x: 1430, y: 100, width: 280, height: 150)
        let frame = FramePlacement.restoredFrame(
            saved: saved, defaultSize: .zero, screens: [builtIn], mainScreen: builtIn)
        XCTAssertEqual(frame.midX, builtIn.midX)
        XCTAssertEqual(frame.midY, builtIn.midY)
    }

    func testNoSavedFrameUsesDefaultSizeCentred() {
        let frame = FramePlacement.restoredFrame(
            saved: nil, defaultSize: CGSize(width: 200, height: 100), screens: [builtIn], mainScreen: builtIn)
        XCTAssertEqual(frame, CGRect(x: 620, y: 400, width: 200, height: 100))
    }

    func testOversizedFrameIsClampedToScreen() {
        let saved = CGRect(x: 5000, y: 5000, width: 3000, height: 2000)
        let frame = FramePlacement.restoredFrame(
            saved: saved, defaultSize: .zero, screens: [builtIn], mainScreen: builtIn)
        XCTAssertEqual(frame, builtIn)
    }

    // MARK: Persistence

    func testSettingsRoundTrip() throws {
        let suite = "FloaTimerTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults)

        XCTAssertEqual(store.load(), AppSettings(), "empty store gives defaults")

        var settings = AppSettings()
        var countdown = TimerConfig(kind: .countdown, name: "Exam")
        countdown.frame = CGRect(x: 10, y: 20, width: 300, height: 160)
        countdown.countdownTarget = 90 * 60
        settings.timers.append(countdown)
        settings.precision = .hundredths
        settings.backgroundOpacity = 0
        settings.countdownBackgroundColor = RGBAColor(red: 0.1, green: 0.2, blue: 0.4)
        settings.stopwatchBackgroundColor = RGBAColor(red: 0.3, green: 0.1, blue: 0.1)
        settings.alertSound = .file(bookmark: Data([1, 2, 3]), name: "ding.aiff")
        settings.soundRepeat = .untilDismissed
        settings.hotKeys[.reset] = nil
        settings.windowLevel = .aboveMainMenu
        store.save(settings)

        XCTAssertEqual(store.load(), settings)
    }

    func testOldSharedBackgroundColourSeedsBothKinds() throws {
        let json = #"{"backgroundColor": {"red": 0.1, "green": 0.2, "blue": 0.3, "alpha": 1}}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        let navy = RGBAColor(red: 0.1, green: 0.2, blue: 0.3)
        XCTAssertEqual(settings.countdownBackgroundColor, navy)
        XCTAssertEqual(settings.stopwatchBackgroundColor, navy)
    }

    func testMissingAndUnknownFieldsFallBackToDefaults() throws {
        let json = #"{"precision": 2, "windowLevel": "bogus", "futureField": 1}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(settings.precision, .hundredths)
        XCTAssertEqual(settings.timers.map(\.kind), [.stopwatch], "default is a single stopwatch")
        XCTAssertEqual(settings.windowLevel, .statusBar, "unreadable value keeps default")
        XCTAssertEqual(settings.hotKeys, HotKeyBinding.defaults)
    }

    func testCorruptBlobGivesDefaults() throws {
        let suite = "FloaTimerTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data("not json".utf8), forKey: SettingsStore.key)
        XCTAssertEqual(SettingsStore(defaults: defaults).load(), AppSettings())
    }
}
