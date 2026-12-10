import AppKit
import Foundation

extension WindowLevelPreference {
    var menuTitle: String {
        switch self {
        case .floating: return "Floating"
        case .statusBar: return "Status Bar (default)"
        case .aboveMainMenu: return "Above Main Menu"
        }
    }
}

/// Window-level actions the menu needs from the app delegate.
@MainActor
protocol TimerWindowActions: AnyObject {
    var areWindowsVisible: Bool { get }
    func toggleWindows()
    func rename(_ timer: TimerModel)
    func close(_ timer: TimerModel)
    func add(_ kind: TimerKind)
}

/// Owns the NSStatusItem: its live title and the full control menu.
/// Stays visible even while the overlays are hidden — it is one of the two
/// escape hatches for a locked or hidden overlay.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let app: AppModel
    private weak var windows: TimerWindowActions?
    private var refreshTimer: Timer?
    private var lastTitle = ""

    private static let presets: [(title: String, seconds: TimeInterval)] = [
        ("1 minute", 60), ("5 minutes", 5 * 60), ("10 minutes", 10 * 60),
        ("15 minutes", 15 * 60), ("25 minutes", 25 * 60), ("30 minutes", 30 * 60),
        ("45 minutes", 45 * 60), ("1 hour", 3600), ("1 hour 30 minutes", 90 * 60),
    ]

    init(app: AppModel, windows: TimerWindowActions) {
        self.app = app
        self.windows = windows
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "FloaTimer")
            // Monospaced digits so a live time doesn't make the item jitter.
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            button.imagePosition = .imageOnly
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        refreshButton()

        // Cheap 2 Hz refresh keeps the optional live title current; .common mode
        // so it survives menu tracking. String-compared, so idle cost is nil.
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshButton() }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    // MARK: Status button

    private func refreshButton() {
        guard let button = statusItem.button else { return }
        var title = ""
        switch app.settings.statusBarDisplay {
        case .off: break
        case .countdown: title = app.activeTimer(.countdown).map { " " + TimeFormatter.string(from: $0.displayTime) } ?? ""
        case .stopwatch: title = app.activeTimer(.stopwatch).map { " " + TimeFormatter.string(from: $0.displayTime) } ?? ""
        }
        if title != lastTitle {
            lastTitle = title
            button.title = title
            button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        }
    }

    // MARK: Menu (rebuilt on every open so it always lists the current timers)

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if app.alert.isPlaying {
            menu.addItem(item("Stop Alarm") { [app] in app.stopAlert() })
            menu.addItem(.separator())
        }

        for timer in app.timers {
            let symbol = timer.kind == .stopwatch ? "stopwatch" : "timer"
            let status = timer.isRunning ? "  " + TimeFormatter.string(from: timer.displayTime) : ""
            let parent = NSMenuItem(title: timer.config.name + status, action: nil, keyEquivalent: "")
            parent.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            parent.submenu = submenu(for: timer)
            menu.addItem(parent)
        }
        if app.timers.isEmpty {
            let empty = NSMenuItem(title: "No timers", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        menu.addItem(item("New Stopwatch") { [weak windows] in windows?.add(.stopwatch) })
        menu.addItem(item("New Countdown") { [weak windows] in windows?.add(.countdown) })
        menu.addItem(.separator())

        menu.addItem(item("Start All") { [app] in app.startAll() })
        menu.addItem(item("Pause All") { [app] in app.pauseAll() })
        menu.addItem(item("Reset All") { [app] in app.resetAll() })
        menu.addItem(.separator())

        let visible = windows?.areWindowsVisible ?? true
        menu.addItem(item(visible ? "Hide Timers" : "Show Timers") { [weak windows] in windows?.toggleWindows() })
        let lock = item("Lock (Click-Through)") { [app] in app.toggleLock() }
        lock.state = app.isLocked ? .on : .off
        menu.addItem(lock)
        menu.addItem(.separator())

        menu.addItem(item("Settings…", key: ",") { [app] in app.openSettingsWindow() })
        // Hidden QA preference: only shown while ⌥ is held as the menu opens.
        if NSEvent.modifierFlags.contains(.option) {
            let levelItem = NSMenuItem(title: "Window Level", action: nil, keyEquivalent: "")
            let levelMenu = NSMenu()
            for level in WindowLevelPreference.allCases {
                let entry = item(level.menuTitle) { [app] in app.settings.windowLevel = level }
                entry.state = app.settings.windowLevel == level ? .on : .off
                levelMenu.addItem(entry)
            }
            levelItem.submenu = levelMenu
            menu.addItem(levelItem)
        }
        menu.addItem(.separator())
        menu.addItem(item("Quit FloaTimer", key: "q") { NSApp.terminate(nil) })
    }

    private func submenu(for timer: TimerModel) -> NSMenu {
        let menu = NSMenu()
        let running = timer.isRunning || timer.pendingStartEnd != nil
        menu.addItem(item(running ? "Pause" : "Start") { timer.toggle() })
        menu.addItem(item("Reset") { timer.reset() })

        switch timer.kind {
        case .stopwatch:
            let lap = item("Lap") { timer.lap() }
            lap.isEnabled = timer.state != .idle
            menu.addItem(lap)
            menu.addItem(item("Show Laps…") { [app] in app.openLapsWindow(timer) })
        case .countdown:
            menu.addItem(item("Add 1 Minute") { timer.adjustCountdown(by: 60) })
            menu.addItem(item("Subtract 1 Minute") { timer.adjustCountdown(by: -60) })
            let presetsItem = NSMenuItem(title: "Start Preset", action: nil, keyEquivalent: "")
            let presets = NSMenu()
            for preset in Self.presets {
                presets.addItem(item(preset.title) { timer.setCountdownAndStart(preset.seconds) })
            }
            presetsItem.submenu = presets
            menu.addItem(presetsItem)
        }
        menu.addItem(.separator())
        menu.addItem(item("Rename…") { [weak windows] in windows?.rename(timer) })
        menu.addItem(item("Close") { [weak windows] in windows?.close(timer) })
        return menu
    }

    // MARK: Closure-backed menu items

    private func item(_ title: String, key: String = "", _ action: @escaping @MainActor () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(ClosureTarget.fire(_:)), keyEquivalent: key)
        let target = ClosureTarget(action)
        item.target = target
        item.representedObject = target  // NSMenuItem.target is weak; this keeps it alive
        return item
    }
}

@MainActor
private final class ClosureTarget: NSObject {
    private let action: @MainActor () -> Void
    init(_ action: @escaping @MainActor () -> Void) { self.action = action }
    @objc func fire(_ sender: NSMenuItem) { action() }
}
