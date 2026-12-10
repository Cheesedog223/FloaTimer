# Build Spec: FloaTimer — a floating macOS timer/stopwatch that survives fullscreen

You are building a native macOS app from scratch. Read this whole spec before writing code.
Work in phases (see "Build order" at the bottom), and run a build after each phase before moving on.

---

## 1. What it is

A tiny always-on-top overlay window containing a **countdown timer** and a **stopwatch**.
It must stay visible on top of every other app — **including apps that are in fullscreen mode**,
including other apps' fullscreen spaces, and including games. It has no dock icon; it is
controlled from a menu bar item and from the overlay itself.

Primary use cases: speedrunning, timed exams/practice, presentations, focus sessions,
recording/streaming (the overlay must appear in screen recordings).

**License:** MIT. **Analytics:** none. **Network access:** none, ever.

---

## 2. Non-negotiable technical requirement: fullscreen visibility

This is the entire reason the app exists. Most floating-window apps fail here. Get it right first.

macOS puts each fullscreen app on its own Space. A normal window — even one with a high window
level — does not follow the user into that Space. Two things are required:

### 2.1 Window type

Use an `NSPanel` subclass, **not** an `NSWindow`, and **not** a SwiftUI `WindowGroup`
(SwiftUI's window scene does not expose the properties below reliably).

```swift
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

        // THE critical line — this is what makes it follow into fullscreen Spaces.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }

    // Borderless panels refuse key status by default; we need it for text entry.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
```

### 2.2 Activation policy

Call `NSApp.setActivationPolicy(.accessory)` at launch and set `LSUIElement` to `true` in
`Info.plist`. This is required, not optional:

- With `.regular` policy the overlay will often refuse to draw over *other* apps' fullscreen spaces.
- `.accessory` + `.nonactivatingPanel` means clicking the overlay does **not** yank the user out
  of the fullscreen app they're in. That behaviour would make the app useless.

### 2.3 Known gotchas — handle these explicitly

- **Level tuning.** `.statusBar` works in most cases. `.floating` is sometimes covered in fullscreen.
  Do **not** reach for `CGShieldingWindowLevel()` — it sits above the screensaver and login window,
  which is antisocial. Expose the level as a hidden preference with three options
  (`floating` / `statusBar` / `mainMenu + 1`) so it can be tuned during manual QA.
- **Re-asserting behaviour.** Some macOS versions drop the panel when the frontmost app enters or
  leaves fullscreen. Observe `NSWorkspace.shared.notificationCenter` for
  `didActivateApplicationNotification` and re-apply `collectionBehavior` and `orderFrontRegardless()`.
  Use `orderFrontRegardless()`, never `makeKeyAndOrderFront(_:)`, for normal show operations.
- **Auto-hiding menu bar.** In fullscreen the menu bar auto-hides. If the overlay is parked at the
  top of the screen it may overlap the revealed menu bar. Acceptable, but note it in the README.
- **Multiple displays.** With `.canJoinAllSpaces` the panel lives on whichever display it was placed
  on. Persist the frame, and on launch validate it against `NSScreen.screens`; if the saved frame is
  entirely off-screen (monitor unplugged), fall back to centering on `NSScreen.main`.

---

## 3. Timing accuracy requirement

Do **not** implement time by accumulating tick intervals (`elapsed += 0.01`). That drifts and is
wrong after any dropped frame, window drag, or system sleep.

- Store an **instant**, not a duration. On start, record `ContinuousClock.now` (or
  `CFAbsoluteTimeGetCurrent()`). On every display tick, compute `elapsed = now - start`.
  On pause, fold elapsed into an accumulator and clear the start instant.
- Use `ContinuousClock` (keeps running across system sleep) rather than `SuspendingClock`.
  A stopwatch left running while the lid is closed should show the real wall-clock elapsed time.
- Redraw at ~30 Hz when displaying hundredths, ~10 Hz for tenths, 1 Hz for whole seconds.
  Use a `Timer` added to `RunLoop.main` in **`.common` mode** — the default mode is starved
  during window drags and menu tracking, which would freeze the display.
- While a timer or stopwatch is running, hold a
  `ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason:)`
  token so App Nap doesn't throttle it. Release it when everything is stopped.
  Make `.idleSystemSleepDisabled` a user preference ("keep Mac awake while running", default off).
- Countdown completion must be computed from the target instant, not from a scheduled `Timer` firing,
  so that a countdown that spans a sleep/wake cycle fires correctly on wake.

---

## 4. Features

### 4.1 Overlay content

- Two stacked readouts: **countdown** and **stopwatch**. Either can be hidden; both can run at once.
- Monospaced digits (`.monospacedDigit` font design) so the layout never jitters.
- Font size scales with the window via `GeometryReader`; floor at 24pt so it stays readable when tiny.
- Per-readout text colour, chosen with `NSColorPanel`.
- Background opacity slider, 0–100%, including fully transparent.
- Precision toggle: whole seconds / tenths / hundredths.

### 4.2 Controls

- Stopwatch: start, pause, resume, reset, **lap/split** (keep a list of laps, show the last 3 inline,
  full list in a detachable window, copyable as plain text).
- Countdown: set target, start, pause, resume, reset, add/subtract time on the fly (+1m, −1m).
- On countdown reaching zero: play a sound, optionally flash the overlay, then **continue counting up
  in a distinct colour** so the user can see how far over they are.
- "Start both" / "Pause both" / "Reset both" convenience actions.
- Optional 3-2-1 delayed start (0–10s, default off), with an optional audible tick.

### 4.3 Time input parsing

Accept a free-text field with a forgiving parser. All of these must work:

| Input | Meaning |
|---|---|
| `25` | 25 minutes |
| `25m`, `25 min`, `25 minutes` | 25 minutes |
| `90s` | 90 seconds |
| `1h30`, `1h30m`, `1:30:00` | 1 hour 30 minutes |
| `5:00` | 5 minutes |
| `2h 15m 30s` | 2h 15m 30s |
| `5pm`, `17:00` | countdown until that clock time today (or tomorrow if past) |

Unparseable input should leave the previous value alone and show an inline error state,
never crash or silently zero out.

### 4.4 Lock / click-through

A lock toggle sets `ignoresMouseEvents = true` so clicks pass through to the app underneath.
Because a locked overlay can't be clicked to unlock, provide **both** escape hatches:
- the menu bar item always works, and
- a global hotkey (see below).

### 4.5 Global hotkeys

Bind: toggle overlay visibility, start/pause stopwatch, start/pause countdown, reset, lock toggle.

**Implementation constraint:** use Carbon's `RegisterEventHotKey` (or the `KeyboardShortcuts`
package by Sindre Sorhus, which wraps it). Do **not** use
`NSEvent.addGlobalMonitorForEvents` — that requires Accessibility permission and triggers a
permission prompt. `RegisterEventHotKey` needs no permission and works inside the App Sandbox.

Hotkeys must be user-rebindable and must default to combinations unlikely to collide
(e.g. `⌃⌥⌘` + a key).

### 4.6 Menu bar item

`NSStatusItem` with:
- optional live time in the status bar text (preference: off / countdown / stopwatch),
- a menu with all controls, presets, settings, and quit,
- keep the status item visible even when the overlay is hidden.

### 4.7 Sounds

Bundle 2 alert sounds plus expose the standard `NSSound` system sounds, plus "choose a file".
Play once / 3× / 5× / until dismissed. Persist a user-picked file via a **security-scoped bookmark**
so it still works after relaunch under the sandbox.

### 4.8 Persistence

`UserDefaults`, single versioned key (e.g. `FloaTimer.settings.v1`) holding a `Codable` struct:
window frame, visible readouts, colours, opacity, precision, sound choice + repeat count,
hotkey bindings, last countdown target, window level preference, launch-at-login flag.

### 4.9 Launch at login

`SMAppService.mainApp.register()` (macOS 13+). Do not use the deprecated
`SMLoginItemSetEnabled` or a login-item helper bundle.

---

## 5. Architecture

- **SwiftUI for views, AppKit for windows.** Views are SwiftUI, hosted in `NSHostingView` inside the
  `OverlayPanel`. Lifecycle is an `NSApplicationDelegate`.
- Single observable `TimerEngine` (an `@Observable` class) owning stopwatch + countdown state.
  It must be testable with an injectable clock so unit tests don't sleep.
- Keep window management (`OverlayWindowController`) completely separate from timing logic.
- No runtime dependencies except optionally `KeyboardShortcuts`. No networking code at all.

### Project setup

- Swift 6, deployment target **macOS 13 Ventura**.
- Generate the Xcode project from a checked-in `project.yml` using
  [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`), so the repo stays
  diffable and `.xcodeproj` is gitignored.
- App Sandbox enabled, with only the user-selected-file read entitlement (for custom sounds).
- Provide these commands and make sure they both pass before you declare a phase done:

```bash
xcodegen generate
xcodebuild -project FloaTimer.xcodeproj -scheme FloaTimer -configuration Debug build
xcodebuild -project FloaTimer.xcodeproj -scheme FloaTimer test
```

---

## 6. Tests

Unit tests (these can and must be automated):

- Time input parser: every row in the table in §4.3, plus malformed input.
- Time formatting at each precision level, including hours rollover and negative/overtime values.
- `TimerEngine` with an injected fake clock: start/pause/resume/reset arithmetic, laps,
  countdown crossing zero into overtime, and a simulated 8-hour jump (sleep/wake) producing the
  correct elapsed time.
- Frame restoration logic: saved frame off-screen → falls back to main screen.

---

## 7. Manual QA checklist (put this in the README)

Automated tests cannot verify the fullscreen behaviour. Write this checklist into `README.md`
and tell me to run it:

1. Overlay visible above a normal windowed app. ✅
2. Put **Safari** in fullscreen (green button). Overlay still visible. ✅
3. Put a **game** or **QuickTime** in fullscreen. Overlay still visible. ✅
4. Click the overlay while a fullscreen app is frontmost — the fullscreen app must **not** be
   dismissed or backgrounded. ✅
5. Switch Spaces with `⌃→`. Overlay follows. ✅
6. Enter Mission Control. Overlay does not animate away or duplicate. ✅
7. Start a QuickTime screen recording — overlay appears in the recording. ✅
8. Lock (click-through) engaged: clicks land on the app beneath; global hotkey still unlocks. ✅
9. Unplug an external display with the overlay on it — overlay reappears on the built-in screen. ✅
10. Start a 10-minute countdown, close the lid for 2 minutes, reopen — remaining time is correct. ✅
11. Quit and relaunch — position, size, colours, and settings are restored. ✅

---

## 8. Deliverables

```
.
├── project.yml
├── Package.resolved (if using KeyboardShortcuts)
├── LICENSE                 # MIT
├── README.md               # what it is, install, build, the QA checklist above,
│                           # and a short section explaining the fullscreen technique
├── .gitignore              # includes *.xcodeproj, DerivedData, .DS_Store
├── FloaTimer/
│   ├── App/                # AppDelegate, activation policy, status item
│   ├── Windows/            # OverlayPanel, OverlayWindowController
│   ├── Core/               # TimerEngine, Clock protocol, TimeParser, TimeFormatter
│   ├── Views/              # SwiftUI overlay + settings views
│   ├── Resources/          # sounds, assets
│   └── Info.plist
└── FloaTimerTests/
```

---

## 9. Build order

Do these in sequence. Build and run after each; do not proceed on a broken build.

1. **Skeleton + the hard part first.** XcodeGen project, accessory-policy app, `OverlayPanel`
   showing a static "00:00" label. Stop and have me run QA steps 1–6. Nothing else matters until
   fullscreen works.
2. `TimerEngine` + `Clock` protocol + formatters + parser, with full unit tests. No UI changes.
3. Wire the engine to the overlay: stopwatch and countdown readouts, start/pause/reset buttons.
4. Menu bar status item and its menu.
5. Persistence and frame restoration.
6. Appearance: colours, opacity, precision toggle, font scaling, lock/click-through.
7. Sounds and countdown completion behaviour, including overtime.
8. Global hotkeys via `RegisterEventHotKey`.
9. Launch at login, README, LICENSE, final pass on the QA checklist.

---

## 10. Style rules

- Swift API Design Guidelines. No force-unwraps outside tests. No `!` on optionals in view code.
- Explain any AppKit workaround with a one-line comment saying *why*, since these are non-obvious
  and future-me will otherwise "clean them up" and break fullscreen.
- Keep the whole thing under ~2500 lines. This is a small utility, not a framework.
- Ask me before adding any dependency beyond `KeyboardShortcuts`.
