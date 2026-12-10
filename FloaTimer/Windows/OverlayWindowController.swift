import AppKit
import Combine
import SwiftUI

/// Owns the floating panel for one timer.
@MainActor
final class OverlayWindowController: NSObject, NSWindowDelegate {
    static let defaultSize = NSSize(width: 260, height: 140)
    private let panel: OverlayPanel
    private let hoverState = OverlayHoverState()
    let timer: TimerModel
    private var subscriptions: Set<AnyCancellable> = []

    var isVisible: Bool { panel.isVisible }

    init(timer: TimerModel, app: AppModel, onClose: @escaping (TimerModel) -> Void) {
        self.timer = timer
        panel = OverlayPanel(contentRect: NSRect(origin: .zero, size: Self.defaultSize))
        super.init()

        panel.minSize = NSSize(width: 230, height: 110)
        let rootView = OverlayView(timer: timer, app: app, hoverState: hoverState) { onClose(timer) }
        panel.contentView = OverlayContentView(rootView: rootView, hoverState: hoverState)
        restoreFrame()
        panel.delegate = self

        app.$settings
            .map(\.windowLevel)
            .removeDuplicates()
            .sink { [weak self] level in self?.panel.level = Self.windowLevel(for: level) }
            .store(in: &subscriptions)

        app.$isLocked
            .sink { [weak self] locked in
                // Click-through: events go to whatever app is underneath.
                self?.panel.ignoresMouseEvents = locked
                if locked { self?.hoverState.isHovering = false }
            }
            .store(in: &subscriptions)

        // Some macOS versions drop the panel from fullscreen Spaces when the
        // frontmost app changes; re-assert behaviour and ordering each time.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(workspaceDidActivateApplication(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        // A display was unplugged or rearranged: pull the overlay back on-screen.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensDidChange(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    func show() {
        // orderFrontRegardless, never makeKeyAndOrderFront: showing the overlay
        // must not deactivate the fullscreen app the user is in.
        panel.orderFrontRegardless()
    }

    func hide() {
        hoverState.isHovering = false
        panel.orderOut(nil)
    }

    func close() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        subscriptions.removeAll()
        panel.delegate = nil
        panel.orderOut(nil)
    }

    /// Puts the title into edit mode. A non-activating panel can take key status
    /// without activating the app, so typing works even over a fullscreen app.
    func beginRename() {
        show()
        panel.makeKey()
        timer.isRenaming = true
    }

    // MARK: Frame persistence

    private func restoreFrame() {
        let frame = FramePlacement.restoredFrame(
            saved: timer.config.frame,
            defaultSize: Self.defaultSize,
            screens: NSScreen.screens.map(\.visibleFrame),
            mainScreen: NSScreen.main?.visibleFrame
        )
        panel.setFrame(frame, display: true)
        saveFrame()
    }

    func windowDidMove(_ notification: Notification) { saveFrame() }
    func windowDidEndLiveResize(_ notification: Notification) { saveFrame() }

    private func saveFrame() {
        if timer.config.frame != panel.frame {
            timer.config.frame = panel.frame
        }
    }

    @objc private func screensDidChange(_ notification: Notification) {
        restoreFrame()
    }

    @objc private func workspaceDidActivateApplication(_ notification: Notification) {
        guard panel.isVisible else { return }  // don't resurrect a user-hidden overlay
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.orderFrontRegardless()
    }

    // .statusBar works in most cases, but .floating is sometimes covered in
    // fullscreen. Never CGShieldingWindowLevel: that sits above the login window.
    private static func windowLevel(for preference: WindowLevelPreference) -> NSWindow.Level {
        switch preference {
        case .floating: return .floating
        case .statusBar: return .statusBar
        case .aboveMainMenu: return NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        }
    }
}
