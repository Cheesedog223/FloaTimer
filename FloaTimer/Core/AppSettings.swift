import CoreGraphics
import Foundation

/// What the status bar item shows next to its icon.
enum StatusBarDisplay: String, Codable, CaseIterable, Sendable {
    case off, countdown, stopwatch
}

/// Hidden QA preference for the overlay's stacking level (see spec §2.3).
enum WindowLevelPreference: String, Codable, CaseIterable, Sendable {
    case floating
    case statusBar
    case aboveMainMenu = "mainMenu+1"
}

struct RGBAColor: Codable, Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double = 1

    static let white = RGBAColor(red: 1, green: 1, blue: 1)
    static let overtimeRed = RGBAColor(red: 1, green: 0.42, blue: 0.38)
    static let black = RGBAColor(red: 0, green: 0, blue: 0)
}

enum AlertSound: Codable, Hashable, Sendable {
    /// A sound shipped in the app bundle's Resources.
    case bundled(String)
    /// One of the standard `/System/Library/Sounds`.
    case system(String)
    /// A user-picked file, kept as a security-scoped bookmark so it survives relaunch under the sandbox.
    case file(bookmark: Data, name: String)

    var displayName: String {
        switch self {
        case .bundled(let name), .system(let name), .file(_, let name): return name
        }
    }
}

enum SoundRepeat: Int, Codable, CaseIterable, Sendable {
    case once = 1, three = 3, five = 5
    case untilDismissed = 0
}

enum HotKeyAction: String, Codable, CaseIterable, Sendable {
    case toggleOverlay, toggleStopwatch, toggleCountdown, reset, toggleLock

    var title: String {
        switch self {
        case .toggleOverlay: return "Show/hide timers"
        case .toggleStopwatch: return "Start/pause last-used stopwatch"
        case .toggleCountdown: return "Start/pause last-used countdown"
        case .reset: return "Reset all"
        case .toggleLock: return "Lock/unlock"
        }
    }
}

/// A global hotkey in Carbon terms (virtual key code + Carbon modifier mask),
/// plus the label shown in Settings.
struct HotKeyBinding: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var carbonModifiers: UInt32
    var display: String

    // Carbon modifier bits (Events.h), duplicated here so Core stays free of Carbon.
    static let cmd: UInt32 = 0x0100
    static let shift: UInt32 = 0x0200
    static let option: UInt32 = 0x0800
    static let control: UInt32 = 0x1000

    /// ⌃⌥⌘ + key: very unlikely to collide with app or system shortcuts.
    private static func hyper(_ keyCode: UInt32, _ letter: String) -> HotKeyBinding {
        HotKeyBinding(keyCode: keyCode, carbonModifiers: control | option | cmd, display: "⌃⌥⌘" + letter)
    }

    static let defaults: [HotKeyAction: HotKeyBinding] = [
        .toggleOverlay: hyper(0x11, "T"),    // kVK_ANSI_T
        .toggleStopwatch: hyper(0x01, "S"),  // kVK_ANSI_S
        .toggleCountdown: hyper(0x08, "C"),  // kVK_ANSI_C
        .reset: hyper(0x0F, "R"),            // kVK_ANSI_R
        .toggleLock: hyper(0x25, "L"),       // kVK_ANSI_L
    ]
}

enum TimerKind: String, Codable, CaseIterable, Sendable {
    case stopwatch, countdown

    var defaultName: String {
        switch self {
        case .stopwatch: return "Stopwatch"
        case .countdown: return "Countdown"
        }
    }
}

/// One timer window: what it is, what it's called, where it sits.
struct TimerConfig: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var kind: TimerKind
    var name: String
    var frame: CGRect?
    /// Fixed so default settings compare equal to themselves.
    static let firstStopwatchID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))

    /// Countdown length (ignored by stopwatches).
    var countdownTarget: TimeInterval = 5 * 60

    init(kind: TimerKind, name: String? = nil, id: UUID = UUID()) {
        self.id = id
        self.kind = kind
        self.name = name ?? kind.defaultName
    }
}

/// Everything persisted, stored as one JSON blob under a versioned UserDefaults key.
struct AppSettings: Codable, Equatable, Sendable {
    /// One entry per timer window. A fresh install starts with a single stopwatch.
    var timers = [TimerConfig(kind: .stopwatch, id: TimerConfig.firstStopwatchID)]
    var countdownColor = RGBAColor.white
    var stopwatchColor = RGBAColor.white
    var overtimeColor = RGBAColor.overtimeRed
    var countdownBackgroundColor = RGBAColor.black
    var stopwatchBackgroundColor = RGBAColor.black
    var backgroundOpacity = 0.55
    var precision = Precision.seconds
    var statusBarDisplay = StatusBarDisplay.off
    var keepAwakeWhileRunning = false
    var alertSound = AlertSound.bundled("Chime")
    var soundRepeat = SoundRepeat.once
    var flashOnFinish = true
    /// 3-2-1 delayed start, in seconds; 0 = off.
    var startDelay = 0
    var tickDuringDelay = true
    var hotKeys = HotKeyBinding.defaults
    var windowLevel = WindowLevelPreference.statusBar
    var launchAtLogin = false
}

extension AppSettings {
    private enum LegacyKeys: String, CodingKey { case backgroundColor }

    static func backgroundColorKey(_ kind: TimerKind) -> WritableKeyPath<AppSettings, RGBAColor> {
        kind == .countdown ? \.countdownBackgroundColor : \.stopwatchBackgroundColor
    }

    /// Tolerant decoding: a missing or unreadable field falls back to its default
    /// instead of throwing away the whole settings blob.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        timers = value(.timers, timers)
        countdownColor = value(.countdownColor, countdownColor)
        stopwatchColor = value(.stopwatchColor, stopwatchColor)
        overtimeColor = value(.overtimeColor, overtimeColor)
        // v0.1 had one background colour for every timer; it seeds both.
        let legacy = try? decoder.container(keyedBy: LegacyKeys.self)
        if let shared = (try? legacy?.decodeIfPresent(RGBAColor.self, forKey: .backgroundColor)) ?? nil {
            countdownBackgroundColor = shared
            stopwatchBackgroundColor = shared
        }
        countdownBackgroundColor = value(.countdownBackgroundColor, countdownBackgroundColor)
        stopwatchBackgroundColor = value(.stopwatchBackgroundColor, stopwatchBackgroundColor)
        backgroundOpacity = value(.backgroundOpacity, backgroundOpacity)
        precision = value(.precision, precision)
        statusBarDisplay = value(.statusBarDisplay, statusBarDisplay)
        keepAwakeWhileRunning = value(.keepAwakeWhileRunning, keepAwakeWhileRunning)
        alertSound = value(.alertSound, alertSound)
        soundRepeat = value(.soundRepeat, soundRepeat)
        flashOnFinish = value(.flashOnFinish, flashOnFinish)
        startDelay = value(.startDelay, startDelay)
        tickDuringDelay = value(.tickDuringDelay, tickDuringDelay)
        hotKeys = value(.hotKeys, hotKeys)
        windowLevel = value(.windowLevel, windowLevel)
        launchAtLogin = value(.launchAtLogin, launchAtLogin)
    }
}

struct SettingsStore {
    static let key = "FloaTimer.settings.v1"
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> AppSettings {
        guard let data = defaults.data(forKey: Self.key),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return settings
    }

    func save(_ settings: AppSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Self.key)
    }
}

enum FramePlacement {
    /// How much of the overlay must overlap a screen for it to count as reachable.
    static let minimumVisible: CGFloat = 40

    /// Returns the saved frame if enough of it is on some screen; otherwise the
    /// same size (clamped) centred on the main screen — e.g. after the external
    /// display it lived on was unplugged.
    static func restoredFrame(
        saved: CGRect?,
        defaultSize: CGSize,
        screens: [CGRect],
        mainScreen: CGRect?
    ) -> CGRect {
        if let saved, screens.contains(where: { isReachable(saved, on: $0) }) {
            return saved
        }
        let size = saved?.size ?? defaultSize
        guard let target = mainScreen ?? screens.first else {
            return CGRect(origin: saved?.origin ?? .zero, size: size)
        }
        let width = min(size.width, target.width)
        let height = min(size.height, target.height)
        return CGRect(x: target.midX - width / 2, y: target.midY - height / 2, width: width, height: height)
    }

    private static func isReachable(_ frame: CGRect, on screen: CGRect) -> Bool {
        let overlap = frame.intersection(screen)
        return !overlap.isNull && overlap.width >= minimumVisible && overlap.height >= minimumVisible
    }
}
