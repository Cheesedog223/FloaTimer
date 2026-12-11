import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var app: AppModel

    var body: some View {
        Form {
            Section("Display") {
                // SwiftUI's ColorPicker on macOS is backed by NSColorPanel.
                ColorPicker("Countdown colour", selection: colorBinding(\.countdownColor), supportsOpacity: false)
                ColorPicker("Stopwatch colour", selection: colorBinding(\.stopwatchColor), supportsOpacity: false)
                ColorPicker("Overtime colour", selection: colorBinding(\.overtimeColor), supportsOpacity: false)
                ColorPicker("Countdown background", selection: colorBinding(\.countdownBackgroundColor), supportsOpacity: false)
                ColorPicker("Stopwatch background", selection: colorBinding(\.stopwatchBackgroundColor), supportsOpacity: false)
                LabeledContent("Background opacity") {
                    Slider(value: $app.settings.backgroundOpacity, in: 0...1)
                    Text("\(Int(app.settings.backgroundOpacity * 100))%").monospacedDigit().frame(width: 40)
                }
                Picker("Precision", selection: $app.settings.precision) {
                    Text("Seconds").tag(Precision.seconds)
                    Text("Tenths").tag(Precision.tenths)
                    Text("Hundredths").tag(Precision.hundredths)
                }
                Picker("Menu bar shows", selection: $app.settings.statusBarDisplay) {
                    Text("Icon only").tag(StatusBarDisplay.off)
                    Text("Last-used countdown").tag(StatusBarDisplay.countdown)
                    Text("Last-used stopwatch").tag(StatusBarDisplay.stopwatch)
                }
            }

            Section("Countdown finished") {
                LabeledContent("Sound") {
                    SoundPicker(app: app)
                    Button("Choose File…") {
                        if let sound = AlertPlayer.chooseFile() { app.settings.alertSound = sound }
                    }
                }
                Picker("Play", selection: $app.settings.soundRepeat) {
                    Text("Once").tag(SoundRepeat.once)
                    Text("3 times").tag(SoundRepeat.three)
                    Text("5 times").tag(SoundRepeat.five)
                    Text("Until dismissed").tag(SoundRepeat.untilDismissed)
                }
                Toggle("Flash the overlay", isOn: $app.settings.flashOnFinish)
            }

            Section("Starting") {
                Stepper(value: $app.settings.startDelay, in: 0...10) {
                    Text(app.settings.startDelay == 0 ? "Delayed start: off" : "Delayed start: \(app.settings.startDelay)s")
                }
                Toggle("Tick each second of the delay", isOn: $app.settings.tickDuringDelay)
                    .disabled(app.settings.startDelay == 0)
            }

            Section("Global hotkeys") {
                ForEach(HotKeyAction.allCases, id: \.self) { action in
                    LabeledContent(action.title) {
                        if app.hotKeyConflicts.contains(action) {
                            Text("In use by another app").font(.caption).foregroundStyle(.red)
                        }
                        HotKeyRecorder(app: app, action: action)
                    }
                }
                Button("Restore Defaults") { app.settings.hotKeys = HotKeyBinding.defaults }
            }

            Section("General") {
                Toggle("Keep Mac awake while a timer runs", isOn: $app.settings.keepAwakeWhileRunning)
                Toggle("Launch at login", isOn: Binding(
                    get: { app.settings.launchAtLogin },
                    // Store what the system actually did, which may not be what was asked.
                    set: { app.settings.launchAtLogin = LoginItem.setEnabled($0) }
                ))
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 640)
    }

    private func colorBinding(_ keyPath: WritableKeyPath<AppSettings, RGBAColor>) -> Binding<Color> {
        Binding(
            get: { app.settings[keyPath: keyPath].color },
            set: { app.settings[keyPath: keyPath] = RGBAColor($0) }
        )
    }
}

/// Click, then press a combo. Esc cancels; Delete clears the binding.
private struct HotKeyRecorder: View {
    @ObservedObject var app: AppModel
    let action: HotKeyAction

    var body: some View {
        let recording = app.recordingHotKey == action
        Button(recording ? "Press keys…" : (app.settings.hotKeys[action]?.display ?? "None")) {
            recording ? app.endHotKeyRecording() : app.beginHotKeyRecording(action)
        }
        .frame(minWidth: 90)
    }
}
