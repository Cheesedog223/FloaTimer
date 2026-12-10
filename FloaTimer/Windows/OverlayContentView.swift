import AppKit
import SwiftUI

// AppKit lets borderless resizable windows be dragged at the edges but never
// shows a resize cursor for them; this hosting view fills that gap.
final class OverlayContentView: NSHostingView<OverlayView> {
    private static let edgeThickness: CGFloat = 8
    private var resizeTrackingArea: NSTrackingArea?
    let hoverState: OverlayHoverState

    init(rootView: OverlayView, hoverState: OverlayHoverState) {
        self.hoverState = hoverState
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    required init(rootView: OverlayView) {
        fatalError("Use init(rootView:hoverState:)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // Manage only our own tracking area; NSHostingView installs its own for SwiftUI.
        if let resizeTrackingArea {
            removeTrackingArea(resizeTrackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        resizeTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        hoverState.isHovering = true
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        hoverState.isHovering = true
        let point = convert(event.locationInWindow, from: nil)
        (resizeCursor(at: point) ?? .arrow).set()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hoverState.isHovering = false
        NSCursor.arrow.set()
    }

    private func resizeCursor(at point: NSPoint) -> NSCursor? {
        let t = Self.edgeThickness
        let nearLeft = point.x < bounds.minX + t
        let nearRight = point.x > bounds.maxX - t
        // Resolve visual top/bottom via isFlipped so diagonal arrows point the right way.
        let nearMinY = point.y < bounds.minY + t
        let nearMaxY = point.y > bounds.maxY - t
        let nearTop = isFlipped ? nearMinY : nearMaxY
        let nearBottom = isFlipped ? nearMaxY : nearMinY

        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition?
            switch (nearLeft, nearRight, nearTop, nearBottom) {
            case (true, _, true, _): position = .topLeft
            case (_, true, true, _): position = .topRight
            case (true, _, _, true): position = .bottomLeft
            case (_, true, _, true): position = .bottomRight
            case (true, _, _, _): position = .left
            case (_, true, _, _): position = .right
            case (_, _, true, _): position = .top
            case (_, _, _, true): position = .bottom
            default: position = nil
            }
            return position.map { NSCursor.frameResize(position: $0, directions: .all) }
        } else {
            // No public diagonal cursors before macOS 15; edges only.
            if nearLeft || nearRight { return .resizeLeftRight }
            if nearTop || nearBottom { return .resizeUpDown }
            return nil
        }
    }
}
