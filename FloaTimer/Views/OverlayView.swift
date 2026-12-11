import AppKit
import SwiftUI

/// Hover state driven by the AppKit tracking area, so it works even though
/// the panel is never the key window.
@MainActor
final class OverlayHoverState: ObservableObject {
    @Published var isHovering = false
}

extension RGBAColor {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }

    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(red: ns.redComponent, green: ns.greenComponent, blue: ns.blueComponent, alpha: ns.alphaComponent)
    }
}

/// One timer window: title, a single big readout, and hover controls.
struct OverlayView: View {
    @ObservedObject var timer: TimerModel
    @ObservedObject var app: AppModel
    @ObservedObject var hoverState: OverlayHoverState
    var onClose: () -> Void

    static let controlBarHeight: CGFloat = 44
    static let readoutClearance: CGFloat = 40
    private var settings: AppSettings { app.settings }

    var body: some View {
        // The readout is centred on the whole window; title and controls float
        // above and below it in bands sized so the digits never run under them.
        ZStack {
            readout
            VStack(spacing: 0) {
                title
                Spacer(minLength: 0)
                Group {
                    if app.alert.isPlaying && timer.isOvertime {
                        stopAlarmButton  // always visible while ringing, hover or not
                    } else {
                        ZStack {
                            // Laps share the bottom band: shown at rest, swapped for the buttons on hover.
                            lapsLine.opacity(hoverState.isHovering ? 0 : 1)
                            ControlBar(timer: timer, showLaps: { app.openLapsWindow(timer) }).opacity(hoverState.isHovering ? 1 : 0)
                        }
                    }
                }
                .frame(height: Self.controlBarHeight)
            }
        }
        .background(background)
        .overlay { delayOverlay }
        .overlay(alignment: .topLeading) {
            closeButton
                .padding(8)
                .opacity(hoverState.isHovering ? 1 : 0)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 6) {
                indicators
                Group {
                    settingsButton
                    lockButton
                }
                .opacity(hoverState.isHovering || timer.showingSettings ? 1 : 0)
            }
            .padding(8)
        }
        .animation(.easeOut(duration: 0.15), value: hoverState.isHovering)
        .padding(4)
    }

    private var background: some View {
        ZStack {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            shape.fill(settings[keyPath: AppSettings.backgroundColorKey(timer.kind)].color.opacity(settings.backgroundOpacity))
            if timer.isFlashing {
                // Hard on/off blink at 2 Hz, derived from the clock so it needs no extra state.
                TimelineView(.periodic(from: .now, by: 0.25)) { context in
                    let on = Int(context.date.timeIntervalSinceReferenceDate * 4) % 2 == 0
                    shape.fill(settings.overtimeColor.color.opacity(on ? 0.8 : 0))
                }
            }
            // Inset so the outer edges stay free for resizing.
            WindowDragArea().padding(4)
        }
    }

    // Double-click the name to rename the timer in place.
    @ViewBuilder private var title: some View {
        if timer.isRenaming {
            RenameField(text: timer.config.name, onCommit: timer.rename(to:)) { timer.isRenaming = false }
                .frame(width: 150, height: 18)
                .padding(.top, 8)
        } else {
            Text(timer.isOvertime ? "\(timer.config.name.uppercased()) · OVERTIME" : timer.config.name.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
                .padding(.horizontal, 28)  // clear of the corner buttons
                .padding(.top, 9)
                .padding(.bottom, 2)
                .allowsHitTesting(false)
                .frame(maxWidth: .infinity)
                // A SwiftUI tap gesture here never fires: the window drag area
                // swallows the clicks, so the drag view itself detects the double-click.
                .background(WindowDragArea { app.beginRename(timer) })
                .help("Double-click to rename")
        }
    }

    private var readoutColor: Color {
        if timer.isOvertime {
            // White while flashing: overtime-coloured digits would vanish into the blink.
            return timer.isFlashing ? .white : settings.overtimeColor.color
        }
        return (timer.kind == .countdown ? settings.countdownColor : settings.stopwatchColor).color
    }

    private var readout: some View {
        GeometryReader { geometry in
            // Digit glyphs are ~0.72 of the font size tall. Leave a band above and
            // below (the buttons are 34pt + 6pt padding) so they stay clear of the
            // title and controls; longer readouts shrink to fit the width.
            let clearHeight = geometry.size.height - 2 * Self.readoutClearance
            let fontSize = max(24, min(clearHeight / 0.72, geometry.size.width * 0.27))
            Text(TimeFormatter.string(from: timer.displayTime, precision: settings.precision))
                .font(.system(size: fontSize, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(readoutColor)
                .lineLimit(1)
                .minimumScaleFactor(0.3)
                .padding(.horizontal, 12)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .allowsHitTesting(false)  // let clicks fall through to the window drag area
    }

    // Last three laps inline; the list button in the control bar opens them all.
    @ViewBuilder private var lapsLine: some View {
        if timer.kind == .stopwatch && !timer.engine.laps.isEmpty {
            let recent = timer.engine.laps.suffix(3).reversed()
            Text(recent.map { "L\($0.id) " + TimeFormatter.string(from: $0.duration, precision: settings.precision) }
                .joined(separator: "   "))
                .font(.system(size: 10, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .allowsHitTesting(false)
        }
    }

    // Big 3-2-1 over the readout while a delayed start is pending.
    @ViewBuilder private var delayOverlay: some View {
        if let remaining = timer.delayRemaining {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.7))
                Text("\(remaining)")
                    .font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
            }
            .onTapGesture { timer.pause() }
            .help("Click to cancel")
        }
    }

    @ViewBuilder private var indicators: some View {
        HStack(spacing: 6) {
            if app.isLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.5))
                    .help("Locked: clicks pass through. Unlock from the menu bar or hotkey.")
            }
        }
    }

    private var stopAlarmButton: some View {
        Button(action: app.stopAlert) {
            Label("Stop alarm", systemImage: "bell.slash.fill")
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(.white))
                .foregroundStyle(.black)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 6)
    }

    private var settingsButton: some View {
        Button { timer.showingSettings.toggle() } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
        }
        .buttonStyle(.plain)
        .help("Colour, opacity and other settings")
        .popover(isPresented: $timer.showingSettings, arrowEdge: .bottom) {
            QuickSettingsView(timer: timer, app: app)
        }
    }

    private var lockButton: some View {
        Button(action: app.toggleLock) {
            Image(systemName: "lock.open.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
        }
        .buttonStyle(.plain)
        .help("Lock all timers: clicks pass through to the app below. Unlock from the menu bar or hotkey.")
    }

    // Single "traffic light": closes this timer window.
    private var closeButton: some View {
        Button(action: onClose) {
            ZStack {
                Circle()
                    .fill(Color(red: 1.0, green: 0.37, blue: 0.34))
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.2), lineWidth: 0.5))
                Image(systemName: "xmark")
                    .font(.system(size: 7, weight: .heavy))
                    .foregroundStyle(Color.black.opacity(0.55))
            }
            .frame(width: 12, height: 12)
        }
        .buttonStyle(.plain)
        .help("Close this timer")
    }
}

private struct ControlBar: View {
    @ObservedObject var timer: TimerModel
    var showLaps: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            let active = timer.isRunning || timer.pendingStartEnd != nil
            button(active ? "pause.fill" : "play.fill", size: 34, help: active ? "Pause" : "Start") { timer.toggle() }
            button("arrow.counterclockwise", size: 30, help: "Reset") { timer.reset() }
                .disabled(timer.state == .idle && timer.pendingStartEnd == nil)
            switch timer.kind {
            case .stopwatch:
                button("flag.fill", size: 24, help: "Lap") { timer.lap() }
                    .disabled(timer.state == .idle)
                button("list.bullet", size: 24, help: "Show all laps", action: showLaps)
                    .disabled(timer.engine.laps.isEmpty)
            case .countdown:
                button("minus", size: 24, help: "−1 minute") { timer.adjustCountdown(by: -60) }
                button("plus", size: 24, help: "+1 minute") { timer.adjustCountdown(by: 60) }
                countdownField
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    private var countdownField: some View {
        TextField("25m", text: $timer.countdownInput)
            .textFieldStyle(.plain)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .frame(width: 58)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.12)))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(timer.countdownInputInvalid ? Color.red : Color.clear, lineWidth: 1)
            )
            .onSubmit { timer.submitCountdownInput() }
            .onChange(of: timer.countdownInput) { _ in timer.clearCountdownInputError() }
            .help("Countdown length, e.g. 25, 1h30, 5pm — press Return")
    }

    private func button(_ symbol: String, size: CGFloat, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.white.opacity(0.16)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Inline title editor. AppKit rather than a SwiftUI TextField so it can take
/// focus on appear without `@FocusState` (whose macro plugin the CLT toolchain lacks).
private struct RenameField: NSViewRepresentable {
    let text: String
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: RenameField
        var done = false
        init(_ parent: RenameField) { self.parent = parent }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.cancelOperation(_:)) {
                done = true
                parent.onCancel()
                return true
            }
            return false
        }

        // Return, Tab or clicking elsewhere all commit.
        func controlTextDidEndEditing(_ notification: Notification) {
            guard !done, let field = notification.object as? NSTextField else { return }
            done = true
            parent.onCommit(field.stringValue)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    /// Grabs focus once it is actually in the window; asking earlier is silently ignored.
    final class FocusingField: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.makeKey()
            window.makeFirstResponder(self)
            currentEditor()?.selectAll(nil)
        }
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = FocusingField(string: text)
        field.delegate = context.coordinator
        field.alignment = .center
        field.font = .systemFont(ofSize: 11, weight: .semibold)
        field.focusRingType = .none
        field.bezelStyle = .roundedBezel
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
    }
}

/// Drags the overlay. `isMovableByWindowBackground` alone does nothing here:
/// SwiftUI content inside an NSHostingView never reports `mouseDownCanMoveWindow`,
/// so the window needs a real AppKit view under the readout to start the drag.
struct WindowDragArea: NSViewRepresentable {
    var onDoubleClick: (() -> Void)?

    final class DragView: NSView {
        var onDoubleClick: (() -> Void)?
        // The panel is never key; without this the first click is swallowed.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2, let onDoubleClick {
                onDoubleClick()
            } else {
                window?.performDrag(with: event)
            }
        }
    }

    func makeNSView(context: Context) -> DragView {
        let view = DragView()
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ nsView: DragView, context: Context) { nsView.onDoubleClick = onDoubleClick }
}
