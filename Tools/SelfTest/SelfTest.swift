import AppKit

/// Scripted end-to-end run used by Tools/selftest.sh. Compiled only into the
/// SELFTEST build; drives the same model/delegate entry points the overlay
/// buttons, menu items and hotkeys call, and prints state plus window IDs so the
/// script can capture each FloaTimer window (and nothing else on screen).
@MainActor
enum SelfTest {
    static func run(app: AppModel, delegate: AppDelegate) {
        Task { @MainActor in
            func step(_ name: String) { print("STEP \(name)"); fflush(stdout) }
            func check(_ ok: Bool, _ what: String) { print(ok ? "PASS \(what)" : "FAIL \(what)"); fflush(stdout) }
            func snap(_ name: String) { print("SNAP \(name)"); fflush(stdout) }
            func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
            @MainActor func panels() -> [NSWindow] { NSApp.windows.filter { $0 is OverlayPanel && $0.isVisible } }
            @MainActor func windows() {
                for w in NSApp.windows where w.isVisible {
                    print("WINDOW \(w.windowNumber) \(type(of: w)) \"\(w.title)\" level=\(w.level.rawValue) ignoresMouse=\(w.ignoresMouseEvents)")
                }
                fflush(stdout)
            }

            if ProcessInfo.processInfo.environment["SELFTEST_PHASE"] == "relaunch" {
                step("relaunch")
                check(app.timers.map(\.config.name) == ["Speedrun", "Countdown"], "timers restored by name (\(app.timers.map(\.config.name)))")
                check(app.timers.map(\.kind) == [.stopwatch, .countdown], "timer kinds restored")
                check(panels().count == 2, "two windows reopened")
                check(app.timers.first?.config.frame?.origin == CGPoint(x: 100, y: 120), "window position restored")
                check(app.timers.last?.engine.countdownDuration == 3, "countdown length restored")
                check(app.settings.precision == .hundredths, "precision restored")
                windows()
                snap("relaunch")
                await wait(1)
                print("DONE"); fflush(stdout)
                return
            }

            step("launch")
            check(NSApp.activationPolicy() == .accessory, "activation policy is .accessory")
            check(app.timers.count == 1 && app.timers.first?.kind == .stopwatch, "default is one stopwatch")
            check(app.timers.first?.config.name == "Stopwatch", "named \"Stopwatch\"")
            check(panels().count == 1, "one window visible")
            check(app.hotKeyConflicts.isEmpty, "all 5 global hotkeys registered (conflicts: \(app.hotKeyConflicts))")
            windows()

            step("drag hit-testing")
            if let content = panels().first?.contentView {
                @MainActor func hit(_ x: CGFloat, _ y: CGFloat) -> NSView? {
                    content.hitTest(content.convert(NSPoint(x: x, y: y), to: content.superview))
                }
                let b = content.bounds
                check(hit(b.midX, b.midY + 10) is WindowDragArea.DragView, "click on digits reaches drag area")
                check(!(hit(b.minX + 2, b.midY) is WindowDragArea.DragView), "resize edge not covered by drag area")
            }

            step("stopwatch")
            guard let stopwatch = app.timers.first else { return }
            stopwatch.start()
            await wait(1.2)
            stopwatch.lap()
            await wait(0.5)
            stopwatch.lap()
            check(stopwatch.isRunning, "stopwatch running")
            check(stopwatch.engine.laps.count == 2, "2 laps recorded")

            step("add countdown")
            delegate.add(.countdown)
            await wait(0.3)
            guard let countdown = app.timers.last, countdown.kind == .countdown else { return check(false, "countdown added") }
            check(panels().count == 2, "second window opened")
            check(countdown.config.name == "Countdown", "named \"Countdown\"")
            countdown.countdownInput = "banana"
            countdown.submitCountdownInput()
            check(countdown.countdownInputInvalid, "\"banana\" flagged")
            countdown.countdownInput = "3s"
            countdown.submitCountdownInput()
            countdown.start()
            check(stopwatch.isRunning && countdown.isRunning, "both timers run at once")
            windows()
            await wait(3.4)
            check(countdown.isOvertime && app.alert.isPlaying && countdown.isFlashing, "countdown overtime: sound + flash")
            check(!stopwatch.isFlashing, "stopwatch window not flashing")
            snap("overtime")
            await wait(0.4)
            app.stopAlert()

            step("add + rename")
            delegate.add(.stopwatch)
            await wait(0.3)
            guard let second = app.timers.last else { return }
            check(second.config.name == "Stopwatch 2", "second stopwatch auto-named \"Stopwatch 2\"")
            check(app.activeTimer(.stopwatch) === second, "hotkey target is the newest stopwatch")
            check(second.config.frame != countdown.config.frame, "new window cascades, not stacked exactly")
            // Double-click the title the way AppKit delivers it: a mouseDown with clickCount 2.
            @MainActor func allViews(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(allViews) }
            let stopwatchPanel = panels().first { ($0.contentView as? OverlayContentView)?.rootView.timer === stopwatch }
            let titleArea = stopwatchPanel?.contentView.map(allViews)?
                .compactMap { $0 as? WindowDragArea.DragView }.first { $0.onDoubleClick != nil }
            check(titleArea != nil, "title has a double-click area")
            if let titleArea, let stopwatchPanel, let content = stopwatchPanel.contentView {
                let titlePoint = titleArea.convert(NSPoint(x: titleArea.bounds.midX, y: titleArea.bounds.midY), to: nil)
                // hitTest takes a point in the superview's coordinates.
                check(content.hitTest(content.superview?.convert(titlePoint, from: nil) ?? titlePoint) === titleArea,
                      "click on the name reaches the double-click area")
                if let event = NSEvent.mouseEvent(with: .leftMouseDown, location: titlePoint, modifierFlags: [],
                                                  timestamp: 0, windowNumber: stopwatchPanel.windowNumber, context: nil,
                                                  eventNumber: 0, clickCount: 2, pressure: 1) {
                    titleArea.mouseDown(with: event)
                }
            }
            await wait(0.4)
            check(stopwatch.isRenaming, "double-clicking the name starts renaming")
            check(stopwatchPanel?.isKeyWindow == true, "window takes keyboard focus for typing")
            let field = stopwatchPanel?.contentView.map(allViews)?.compactMap { $0 as? NSTextField }.first
            check(field?.currentEditor() != nil, "rename field is focused")
            windows()
            snap("renaming")
            field?.currentEditor()?.selectAll(nil)
            field?.currentEditor()?.insertText("Typed Name")
            stopwatchPanel?.makeFirstResponder(nil)  // clicking away commits, like Return
            await wait(0.3)
            check(stopwatch.config.name == "Typed Name" && !stopwatch.isRenaming, "typed name committed (\(stopwatch.config.name))")
            stopwatch.rename(to: "  Speedrun  ")
            check(stopwatch.config.name == "Speedrun", "renamed and trimmed")
            check(app.settings.timers.first?.name == "Speedrun", "new name persisted")
            stopwatch.rename(to: "   ")
            check(stopwatch.config.name == "Speedrun", "blank name ignored")
            second.start()
            // Show hover controls on every window so the capture includes the buttons.
            panels().forEach { ($0.contentView as? OverlayContentView)?.hoverState.isHovering = true }
            await wait(0.6)
            snap("three")
            await wait(0.4)
            panels().forEach { ($0.contentView as? OverlayContentView)?.hoverState.isHovering = false }

            step("hotkey target")
            stopwatch.lap()  // using a timer makes it the hotkey target again
            check(app.activeTimer(.stopwatch) === stopwatch, "last-used stopwatch becomes hotkey target")

            step("close")
            delegate.close(second)
            await wait(0.3)
            check(app.timers.count == 2 && panels().count == 2, "closed timer's window gone")

            step("lock")
            app.toggleLock()
            await wait(0.2)
            check(panels().allSatisfy(\.ignoresMouseEvents), "lock makes every window click-through")
            app.toggleLock()
            await wait(0.2)
            check(panels().allSatisfy { !$0.ignoresMouseEvents }, "unlock restores clicks")

            step("hide/show all")
            delegate.toggleWindows()
            check(panels().isEmpty, "all windows hidden")
            delegate.toggleWindows()
            check(panels().count == 2, "all windows shown")

            step("delayed start")
            app.resetAll()
            app.settings.startDelay = 3
            stopwatch.start()
            await wait(0.4)
            check(stopwatch.delayRemaining == 3, "3-2-1 pending")
            snap("delay")
            await wait(3.2)
            check(stopwatch.isRunning, "stopwatch started after delay")
            app.settings.startDelay = 0
            app.settings.precision = .hundredths

            step("quick settings popover")
            app.settings.stopwatchBackgroundColor = QuickSettingsView.backgroundSwatches[2]
            app.settings.countdownBackgroundColor = QuickSettingsView.backgroundSwatches[5]
            stopwatch.showingSettings = true
            await wait(1)
            check(NSApp.windows.contains { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }, "gear popover opens")
            windows()
            snap("popover")
            await wait(1)
            app.toggleLock()
            await wait(0.5)
            check(!stopwatch.showingSettings, "locking closes the popover")
            app.toggleLock()
            if let countdown = app.timers.first(where: { $0.kind == .countdown }) {
                countdown.showingSettings = true
                await wait(1)
                windows()
                snap("popover-countdown")
                await wait(1)
                countdown.showingSettings = false
                check(app.settings.countdownBackgroundColor != app.settings.stopwatchBackgroundColor,
                      "countdown and stopwatch backgrounds set separately")
            }

            step("laps + settings windows")
            stopwatch.lap()
            app.openLapsWindow(stopwatch)
            app.openSettingsWindow()
            await wait(1.5)
            windows()
            snap("windows")
            await wait(1.5)

            step("move")
            panels().first { ($0.contentView as? OverlayContentView)?.rootView.timer === stopwatch }?
                .setFrameOrigin(CGPoint(x: 100, y: 120))
            await wait(0.3)
            check(app.settings.timers.first?.frame?.origin == CGPoint(x: 100, y: 120), "moved frame saved")

            print("DONE"); fflush(stdout)
        }
    }
}
