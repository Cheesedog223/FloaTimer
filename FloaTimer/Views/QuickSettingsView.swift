import SwiftUI

/// Popover behind each window's gear button: the settings people tweak most,
/// right on the timer. Everything else stays in the full Settings window.
struct QuickSettingsView: View {
    @ObservedObject var timer: TimerModel
    @ObservedObject var app: AppModel

    // Swatches rather than ColorPicker: NSColorPanel opens at .floating level,
    // underneath the overlay and this popover, so it would be unreachable.
    static let swatches: [RGBAColor] = [
        .white,
        RGBAColor(red: 1, green: 0.84, blue: 0.04),   // yellow
        RGBAColor(red: 1, green: 0.62, blue: 0.04),   // orange
        .overtimeRed,
        RGBAColor(red: 1, green: 0.4, blue: 0.7),     // pink
        RGBAColor(red: 0.75, green: 0.5, blue: 1),    // purple
        RGBAColor(red: 0.35, green: 0.65, blue: 1),   // blue
        RGBAColor(red: 0.35, green: 0.9, blue: 0.95), // cyan
        RGBAColor(red: 0.3, green: 0.85, blue: 0.45), // green
    ]

    static let backgroundSwatches: [RGBAColor] = [
        .black,
        RGBAColor(red: 0.25, green: 0.25, blue: 0.27),  // graphite
        RGBAColor(red: 0.08, green: 0.15, blue: 0.35),  // navy
        RGBAColor(red: 0.05, green: 0.3, blue: 0.32),   // teal
        RGBAColor(red: 0.07, green: 0.3, blue: 0.12),   // forest
        RGBAColor(red: 0.35, green: 0.08, blue: 0.1),   // wine
        RGBAColor(red: 0.28, green: 0.1, blue: 0.4),    // plum
        RGBAColor(red: 0.45, green: 0.25, blue: 0.05),  // amber
        .white,
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Colours apply to every \(timer.kind == .countdown ? "countdown" : "stopwatch"); the rest to all timers.")
                .font(.caption).foregroundStyle(.secondary)

            if timer.kind == .countdown {
                swatchRow("Countdown colour", \.countdownColor)
                swatchRow("Overtime colour", \.overtimeColor)
            } else {
                swatchRow("Stopwatch colour", \.stopwatchColor)
            }

            swatchRow("Background colour", AppSettings.backgroundColorKey(timer.kind), swatches: Self.backgroundSwatches, mark: .white)

            labeled("Background opacity") {
                HStack {
                    Slider(value: $app.settings.backgroundOpacity, in: 0...1)
                    Text("\(Int(app.settings.backgroundOpacity * 100))%").monospacedDigit().frame(width: 36, alignment: .trailing)
                }
            }

            labeled("Precision") {
                Picker("Precision", selection: $app.settings.precision) {
                    Text("Seconds").tag(Precision.seconds)
                    Text("Tenths").tag(Precision.tenths)
                    Text("Hundredths").tag(Precision.hundredths)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Stepper(value: $app.settings.startDelay, in: 0...10) {
                Text(app.settings.startDelay == 0 ? "Delayed start: off" : "Delayed start: \(app.settings.startDelay)s")
            }

            if timer.kind == .countdown {
                Divider()
                labeled("When finished") {
                    SoundPicker(app: app)
                    Picker("Play", selection: $app.settings.soundRepeat) {
                        Text("Once").tag(SoundRepeat.once)
                        Text("3 times").tag(SoundRepeat.three)
                        Text("5 times").tag(SoundRepeat.five)
                        Text("Until stopped").tag(SoundRepeat.untilDismissed)
                    }
                    .labelsHidden()
                }
                Toggle("Flash the window", isOn: $app.settings.flashOnFinish)
            }

            Divider()
            HStack {
                Button("Rename…") {
                    timer.showingSettings = false
                    app.beginRename(timer)
                }
                Spacer()
                Button("All Settings…") {
                    timer.showingSettings = false
                    app.openSettingsWindow()
                }
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.medium))
            content()
        }
    }

    private func swatchRow(
        _ title: String,
        _ keyPath: WritableKeyPath<AppSettings, RGBAColor>,
        swatches: [RGBAColor] = swatches,
        mark: Color = .black
    ) -> some View {
        labeled(title) {
            HStack(spacing: 6) {
                ForEach(swatches.indices, id: \.self) { index in
                    let swatch = swatches[index]
                    let selected = app.settings[keyPath: keyPath].isClose(to: swatch)
                    Button { app.settings[keyPath: keyPath] = swatch } label: {
                        Circle()
                            .fill(swatch.color)
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(Color.gray.opacity(0.5), lineWidth: 0.5))
                            .overlay {
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .heavy))
                                        .foregroundStyle(swatch == .white ? Color.black.opacity(0.7) : mark)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

extension RGBAColor {
    /// Colours round-trip through NSColor, so exact equality is too strict.
    func isClose(to other: RGBAColor) -> Bool {
        abs(red - other.red) < 0.02 && abs(green - other.green) < 0.02 && abs(blue - other.blue) < 0.02
    }
}

/// Bundled, system and chosen-file sounds, plus a preview button.
struct SoundPicker: View {
    @ObservedObject var app: AppModel

    var body: some View {
        HStack {
            Picker("Sound", selection: Binding(get: { app.settings.alertSound }, set: { app.settings.alertSound = $0 })) {
                ForEach(AlertPlayer.bundledSounds, id: \.self) { Text($0).tag(AlertSound.bundled($0)) }
                Divider()
                ForEach(AlertPlayer.systemSounds, id: \.self) { Text($0).tag(AlertSound.system($0)) }
                if case .file = app.settings.alertSound {
                    Divider()
                    Text(app.settings.alertSound.displayName).tag(app.settings.alertSound)
                }
            }
            .labelsHidden()
            Button { app.alert.play(app.settings.alertSound, repeat: .once) } label: {
                Image(systemName: "play.fill")
            }
            .help("Preview")
        }
    }
}
