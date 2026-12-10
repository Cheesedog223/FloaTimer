import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, TimerWindowActions {
    #if SELFTEST
    // Separate defaults domain so a self-test run never touches real settings.
    private let app = AppModel(store: SettingsStore(defaults: UserDefaults(suiteName: "FloaTimer.selftest") ?? .standard))
    #else
    private let app = AppModel()
    #endif
    private var overlays: [UUID: OverlayWindowController] = [:]
    private var lapsWindows: [UUID: AuxiliaryWindow<LapsView>] = [:]
    private var settingsWindow: AuxiliaryWindow<SettingsView>?
    private var statusItemController: StatusItemController?
    private var hotKeys: HotKeyCenter?
    private(set) var areWindowsVisible = true
    private var subscriptions: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // .accessory + LSUIElement: a .regular app often refuses to draw over
        // other apps' fullscreen Spaces, and would steal focus when clicked.
        NSApp.setActivationPolicy(.accessory)

        let app = self.app
        let settings = AuxiliaryWindow(title: "FloaTimer Settings") { SettingsView(app: app) }
        settingsWindow = settings
        app.openSettingsWindow = { settings.show() }
        app.openLapsWindow = { [weak self] timer in self?.showLaps(for: timer) }
        app.beginRename = { [weak self] timer in self?.rename(timer) }

        // One floating panel per timer, kept in step with the model's list.
        app.$timers
            .sink { [weak self] timers in self?.syncWindows(with: timers) }
            .store(in: &subscriptions)

        statusItemController = StatusItemController(app: app, windows: self)

        let hotKeys = HotKeyCenter { [weak self] action in self?.perform(action) }
        self.hotKeys = hotKeys
        // Re-register whenever bindings change; stand down while Settings records a new combo.
        app.$settings.map(\.hotKeys).removeDuplicates()
            .combineLatest(app.$recordingHotKey.map { $0 != nil }.removeDuplicates())
            .sink { [weak app] bindings, recording in
                if recording {
                    hotKeys.unregisterAll()
                } else {
                    app?.hotKeyConflicts = hotKeys.register(bindings)
                }
            }
            .store(in: &subscriptions)

        #if SELFTEST
        SelfTest.run(app: app, delegate: self)
        #endif

        // Keep the persisted flag honest if the user changed it in System Settings.
        if app.settings.launchAtLogin != LoginItem.isEnabled {
            app.settings.launchAtLogin = LoginItem.isEnabled
        }
    }

    // MARK: Windows

    private func syncWindows(with timers: [TimerModel]) {
        let ids = Set(timers.map(\.id))
        for (id, controller) in overlays where !ids.contains(id) {
            controller.close()
            overlays[id] = nil
            lapsWindows[id] = nil
        }
        for timer in timers where overlays[timer.id] == nil {
            let controller = OverlayWindowController(timer: timer, app: app) { [weak self] in self?.close($0) }
            overlays[timer.id] = controller
            if areWindowsVisible { controller.show() }
        }
    }

    func overlay(for timer: TimerModel) -> OverlayWindowController? { overlays[timer.id] }

    func toggleWindows() {
        areWindowsVisible.toggle()
        overlays.values.forEach { areWindowsVisible ? $0.show() : $0.hide() }
    }

    func add(_ kind: TimerKind) {
        if !areWindowsVisible { toggleWindows() }
        app.addTimer(kind)
    }

    func close(_ timer: TimerModel) { app.removeTimer(timer) }

    func rename(_ timer: TimerModel) {
        if !areWindowsVisible { toggleWindows() }
        overlays[timer.id]?.beginRename()
    }

    private func showLaps(for timer: TimerModel) {
        let window = lapsWindows[timer.id] ?? AuxiliaryWindow(title: "Laps — \(timer.config.name)") { LapsView(timer: timer) }
        lapsWindows[timer.id] = window
        window.show()
    }

    // MARK: Hotkeys

    private func perform(_ action: HotKeyAction) {
        switch action {
        case .toggleOverlay: toggleWindows()
        case .toggleStopwatch: app.activeTimer(.stopwatch)?.toggle()
        case .toggleCountdown: app.activeTimer(.countdown)?.toggle()
        case .reset: app.resetAll()
        case .toggleLock:
            app.toggleLock()
            // Unlocking hidden overlays would otherwise look like nothing happened.
            if !app.isLocked && !areWindowsVisible { toggleWindows() }
        }
    }
}
