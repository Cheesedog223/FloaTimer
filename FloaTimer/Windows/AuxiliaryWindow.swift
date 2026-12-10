import AppKit
import SwiftUI

/// A small titled window (Laps, Settings) hosting a SwiftUI view, created lazily
/// and reused. It opens on the user's current Space, including over a fullscreen app.
@MainActor
final class AuxiliaryWindow<Content: View> {
    private let title: String
    private let makeContent: () -> Content
    private var window: NSWindow?

    init(title: String, content: @escaping () -> Content) {
        self.title = title
        makeContent = content
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        // An accessory app has to activate itself, or its window opens behind others
        // and can't take keyboard focus.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: .zero,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: makeContent())
        // Without these the window would open on the desktop Space and macOS would
        // switch the user out of their fullscreen app to show it.
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.level = .floating
        window.center()
        return window
    }
}
