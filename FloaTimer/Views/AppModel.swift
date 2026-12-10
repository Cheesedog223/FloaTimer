import AppKit
import Combine
import Foundation

/// App-wide state: persisted settings, the list of timers, click-through lock,
/// the shared alert player and hotkey bookkeeping.
@MainActor
final class AppModel: ObservableObject {
    let alert = AlertPlayer()
    private let store: SettingsStore

    @Published var settings: AppSettings {
        didSet { settingsDidChange(from: oldValue) }
    }
    @Published private(set) var timers: [TimerModel] = []
    /// Click-through for every timer window. Deliberately not persisted:
    /// relaunching into a locked overlay would confuse.
    @Published private(set) var isLocked = false
    /// Hotkeys that `RegisterEventHotKey` refused (usually taken by another app).
    @Published var hotKeyConflicts: Set<HotKeyAction> = []
    /// Set while Settings is capturing a new hotkey, so the old bindings don't fire.
    @Published private(set) var recordingHotKey: HotKeyAction?
    private var hotKeyMonitor: Any?

    /// The timer of each kind used most recently; hotkeys and the menu bar title act on it.
    private var lastUsed: [TimerKind: UUID] = [:]

    /// Wired up by the app delegate.
    var openLapsWindow: (TimerModel) -> Void = { _ in }
    var openSettingsWindow: () -> Void = {}
    var beginRename: (TimerModel) -> Void = { _ in }

    private var subscriptions: Set<AnyCancellable> = []

    init(store: SettingsStore = SettingsStore()) {
        self.store = store
        settings = store.load()
        timers = settings.timers.map { TimerModel(config: $0, app: self) }
        alert.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &subscriptions)
    }

    private func settingsDidChange(from old: AppSettings) {
        store.save(settings)
        if settings.precision != old.precision || settings.keepAwakeWhileRunning != old.keepAwakeWhileRunning {
            timers.forEach { $0.settingsDidChange() }
        }
    }

    // MARK: Timers

    @discardableResult
    func addTimer(_ kind: TimerKind) -> TimerModel {
        let sameKind = timers.filter { $0.config.kind == kind }.count
        var config = TimerConfig(kind: kind, name: sameKind == 0 ? kind.defaultName : "\(kind.defaultName) \(sameKind + 1)")
        // Cascade from the newest window so the new one doesn't land exactly on top.
        if let last = timers.last?.config.frame {
            config.frame = last.offsetBy(dx: 30, dy: -30)
        }
        let timer = TimerModel(config: config, app: self)
        timers.append(timer)
        noteUsed(timer)
        saveTimers()
        return timer
    }

    func removeTimer(_ timer: TimerModel) {
        timer.prepareForRemoval()
        timers.removeAll { $0 === timer }
        saveTimers()
    }

    /// Called by a timer whenever its name, frame or countdown length changes.
    func saveTimers() {
        settings.timers = timers.map(\.config)
    }

    func noteUsed(_ timer: TimerModel) {
        lastUsed[timer.config.kind] = timer.id
    }

    /// Most recently used timer of a kind, falling back to the first one.
    func activeTimer(_ kind: TimerKind) -> TimerModel? {
        let candidates = timers.filter { $0.config.kind == kind }
        return candidates.first { $0.id == lastUsed[kind] } ?? candidates.first
    }

    func startAll() { timers.forEach { $0.start() } }
    func pauseAll() { timers.forEach { $0.pause() } }
    func resetAll() { stopAlert(); timers.forEach { $0.reset() } }

    // MARK: Lock & alert

    func toggleLock() {
        isLocked.toggle()
        // A locked window ignores clicks, so an open popover could never be dismissed.
        if isLocked { timers.forEach { $0.showingSettings = false } }
    }

    func stopAlert() {
        alert.stop()
        timers.forEach { $0.stopFlashing() }
    }

    // MARK: Hotkey recording

    func beginHotKeyRecording(_ action: HotKeyAction) {
        endHotKeyRecording()
        recordingHotKey = action
        // A local monitor only sees our own key events, so it needs no permission.
        hotKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.record(event, for: action) }
            return nil
        }
    }

    func endHotKeyRecording() {
        if let hotKeyMonitor { NSEvent.removeMonitor(hotKeyMonitor) }
        hotKeyMonitor = nil
        recordingHotKey = nil
    }

    private func record(_ event: NSEvent, for action: HotKeyAction) {
        switch event.keyCode {
        case 53:  // Esc cancels
            break
        case 51, 117:  // Delete / Forward Delete clears
            settings.hotKeys[action] = nil
        default:
            guard let binding = HotKeyBinding(event: event) else {
                NSSound.beep()  // needs ⌘, ⌃ or ⌥; keep listening
                return
            }
            for (other, existing) in settings.hotKeys where other != action
                && existing.keyCode == binding.keyCode && existing.carbonModifiers == binding.carbonModifiers {
                settings.hotKeys[other] = nil  // one combo, one action
            }
            settings.hotKeys[action] = binding
        }
        endHotKeyRecording()
    }
}
