import AppKit

final class OverlayPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true

        // Height in the stacking order.
        level = .statusBar

        // THE critical line — this is what makes the panel follow the user
        // into other apps' fullscreen Spaces. Do not "simplify" this away.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }

    // Borderless panels refuse key status by default; we need it for text entry.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
